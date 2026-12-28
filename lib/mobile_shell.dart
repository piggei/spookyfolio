import 'app_view_preferences.dart';
import 'localized_portfolio_failure.dart';
import 'activity_data_changes.dart';
import 'display_format.dart';
import 'locale_preferences.dart';
import 'l10n/generated/app_localizations.dart';
import 'financial_read_context.dart';
import 'balance_management_service.dart';
import 'cash_service.dart';

import 'package:material_ui/material_ui.dart';

import 'app_version_title.dart';
import 'about_page.dart';
import 'activity_feed.dart';
import 'activity_session_lease.dart';
import 'accounts_page.dart';
import 'account_write_models.dart';
import 'account_management_service.dart';
import 'portfolio_client.dart';
import 'holdings_page.dart';
import 'return_chart.dart';
import 'invested_earned_chart.dart';
import 'allocations_page.dart';
import 'portfolio_targets_page.dart';
import 'portfolio_targets_service.dart';
import 'portfolio_pnl_models.dart';
import 'portfolio_pnl_page.dart';
import 'portfolio_pnl_service.dart';
import 'markets_page.dart';

/// Hierarchical shell. Navigation shares a snapshot and retains visited pages.
class MobileShell extends StatefulWidget {
  const MobileShell({
    super.key,
    required this.serverUrl,
    required this.jwt,
    required this.onSignOut,
    this.edition = 'Ghostfolio',
    this.isGhostfolioNg = false,
    this.sessionLease,
    this.client,
    this.accountService,
    this.cashService,
    this.balanceService,
    this.themeMode = ThemeMode.dark,
    this.onThemeChanged,
    this.viewPreferences,
  });

  final String serverUrl;
  final String jwt;
  final String edition;
  final bool isGhostfolioNg;
  final ActivitySessionLease? sessionLease;
  final Future<void> Function() onSignOut;
  final PortfolioClient? client;
  final AccountManagementService? accountService;
  final CashService? cashService;
  final BalanceManagementService? balanceService;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode)? onThemeChanged;
  final AppViewPreferences? viewPreferences;

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell>
    with ActivityDataObserver<MobileShell> {
  static const _ranges = <String>['1d', 'wtd', 'mtd', 'ytd', '1y', '5y', 'max'];

  late Future<_Snapshot> _data;
  _Snapshot? _lastSnapshot;
  int _sessionRevision = 0;
  GhostfolioProfile? _financialProfile;
  int _financialRevision = 0;
  int _authorizationRevision = 0;
  GhostfolioProfile? _authorizationProfile;
  static const _contextRetryDelays = [
    Duration(milliseconds: 250),
    Duration(milliseconds: 750),
  ];
  int _authorizationRecoveries = 0;
  int _accountsRevision = 0;
  bool _accountsRequested = false;
  late _ShellNavigation _navigation;
  Future<FinancialRead<PortfolioTargetsData>>? _goalsData;
  Future<FinancialRead<PortfolioTargetsData>>? _gestureGoals;
  bool _goalsRequested = false;
  String? _goalsAccountId;
  int _goalsRevision = 0;
  int _pnlRevision = 0;
  final _menuController = MenuController();
  bool _menuOpen = false;
  bool _allocationsRequested = false;
  Future<FinancialRead<PortfolioSnapshot>>? _allocationsData;
  Future<FinancialRead<PortfolioSnapshot>>? _gestureAllocations;
  int _snapshotRevision = 0;
  bool _snapshotPending = false;
  Future<_Snapshot>? _gestureSnapshot;
  String _range = 'max';
  String? _accountId;
  String? _accountName;
  Future<FinancialRead<PortfolioAccountsCatalog>>? _accountsFuture;
  final _activityKey = GlobalKey<ActivityFeedState>();

  @override
  void initState() {
    super.initState();
    _navigation = _ShellNavigation(isGhostfolioNg: widget.isGhostfolioNg);
    _navigation.updateVisibility(
      showPnl: widget.viewPreferences?.showPnl ?? true,
      showTargets: widget.viewPreferences?.showTargets ?? true,
    );
    _navigation.updateZen(widget.viewPreferences?.forceZen ?? false);
    _localPresentation = widget.viewPreferences?.forcePresentation ?? false;
    widget.viewPreferences?.addListener(_onViewPreferencesChanged);
    _refresh();
  }

  @override
  void didUpdateWidget(covariant MobileShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewPreferences, widget.viewPreferences)) {
      oldWidget.viewPreferences?.removeListener(_onViewPreferencesChanged);
      widget.viewPreferences?.addListener(_onViewPreferencesChanged);
    }
    if (widget.jwt != oldWidget.jwt ||
        widget.serverUrl != oldWidget.serverUrl ||
        widget.isGhostfolioNg != oldWidget.isGhostfolioNg ||
        !identical(widget.sessionLease, oldWidget.sessionLease)) {
      _navigation = _ShellNavigation(isGhostfolioNg: widget.isGhostfolioNg);
      _navigation.updateVisibility(
        showPnl: widget.viewPreferences?.showPnl ?? true,
        showTargets: widget.viewPreferences?.showTargets ?? true,
      );
      _navigation.updateZen(widget.viewPreferences?.forceZen ?? false);
      _localPresentation = widget.viewPreferences?.forcePresentation ?? false;
      _goalsRequested = false;
      _goalsData = null;
      _gestureGoals = null;
      _goalsAccountId = null;
      _goalsRevision++;
      _pnlRevision++;
      _allocationsRequested = false;
      _allocationsData = null;
      _range = 'max';
      _accountId = null;
      _accountName = null;
      _accountsFuture = null;
      _accountsRequested = false;
      _lastSnapshot = null;
      _financialProfile = null;
      _authorizationProfile = null;
      _financialRevision++;
      _accountsRevision++;
      _sessionRevision++;
      _savingSharedSettings = false;
      final revision = _sessionRevision;
      final shellRoute = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || revision != _sessionRevision) return;
        _menuController.close();
        // Detail routes and account sheets also belong to the old session.
        if (shellRoute != null && shellRoute.isActive) {
          shellRoute.navigator?.popUntil((route) => route == shellRoute);
        }
      });
      _refresh();
    } else if (!identical(oldWidget.viewPreferences, widget.viewPreferences)) {
      _onViewPreferencesChanged();
    }
  }

  @override
  void dispose() {
    widget.viewPreferences?.removeListener(_onViewPreferencesChanged);
    super.dispose();
  }

  bool _localPresentation = false;

  void _onViewPreferencesChanged() {
    if (!mounted) return;
    final serverZen =
        (_authorizationProfile ?? _financialProfile)?.isZenView ?? false;
    final zen = widget.viewPreferences?.zenEnabled(serverZen) ?? serverZen;
    final presentation = widget.viewPreferences?.forcePresentation ?? false;
    final presentationChanged = _localPresentation != presentation;
    final showPnl = widget.viewPreferences?.showPnl ?? true;
    final showTargets = widget.viewPreferences?.showTargets ?? true;
    final visibilityChanged =
        _navigation.showPnl != showPnl ||
        _navigation.showTargets != showTargets;
    final displayChanged = _navigation.zen != zen || presentationChanged;
    if (!visibilityChanged && !displayChanged) return;
    setState(() {
      if (visibilityChanged) {
        _applyMobileVisibility(showPnl: showPnl, showTargets: showTargets);
      }
      if (!displayChanged) return;
      _localPresentation = presentation;
      if (presentationChanged) {
        _authorizationRevision++;
        _financialRevision++;
        _pnlRevision++;
        _goalsRevision++;
        _accountsRevision++;
        _goalsRequested = false;
        _goalsData = null;
        _gestureGoals = null;
        _goalsAccountId = null;
        _allocationsRequested = false;
        _allocationsData = null;
        _gestureAllocations = null;
        _accountsRequested = false;
        _accountsFuture = null;
        _navigation.selectSection(_Section.settings);
        _navigation.selectSubsection(_Section.dashboard, 0);
        _navigation.selectSubsection(_Section.portfolio, 0);
      }
      _applyZen(zen);
      _lastSnapshot = null;
      _gestureSnapshot = null;
      _refresh();
    });
    if (presentationChanged) {
      final session = _sessionRevision;
      final revision = _authorizationRevision;
      final shellRoute = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_currentSession(session) || revision != _authorizationRevision) {
          return;
        }
        _menuController.close();
        if (shellRoute != null && shellRoute.isActive) {
          shellRoute.navigator?.popUntil((route) => route == shellRoute);
        }
      });
    }
  }

  void _applyZen(bool zen) {
    if (_navigation.zen == zen) return;
    _navigation.updateZen(zen);
    _pnlRevision++;
    _goalsRevision++;
    _goalsRequested = false;
    _goalsData = null;
    _gestureGoals = null;
    _goalsAccountId = null;
    _allocationsRequested = false;
    _allocationsData = null;
    _gestureAllocations = null;
  }

  @override
  void activityDataInvalidated() {
    if (widget.sessionLease?.isValid != true) return;
    _accountsFuture = null;
    _pnlRevision++;
    _refresh();
    _invalidateGoals();
  }

  // Only verified, current requests can advance the shared financial context.
  // Currency changes are read invalidations, not Activity mutations.
  void _acceptFinancialContext(
    GhostfolioProfile profile, {
    required String source,
  }) {
    final previous = _financialProfile;
    _financialProfile = profile;
    _applyZen(
      widget.viewPreferences?.zenEnabled(profile.isZenView) ??
          profile.isZenView,
    );
    if (previous == null) return;

    final financialChanged = !sameFinancialContext(previous, profile);
    final targetsChanged = !sameTargetsContext(previous, profile);

    if (financialChanged) {
      _financialRevision++;
      _pnlRevision++;
    }

    if (source != 'goals' && (financialChanged || targetsChanged)) {
      _invalidateGoals();
    }

    if (!financialChanged) return;
    if (source != 'snapshot' && source != 'allocations') _refresh();
    if (source != 'accounts' && _accountsRequested) {
      _reloadAccountsCatalog();
      _accountsRevision++;
    }
  }

  void _applyMobileVisibility({
    required bool showPnl,
    required bool showTargets,
  }) {
    if (_navigation.showPnl && !showPnl) {
      _pnlRevision++;
    }
    if (_navigation.showTargets && !showTargets) {
      _goalsRevision++;
      _goalsRequested = false;
      _goalsData = null;
      _gestureGoals = null;
      _goalsAccountId = null;
    }
    _navigation.updateVisibility(showPnl: showPnl, showTargets: showTargets);
  }

  // An observed authorization change is a cache boundary, even if the
  // request that discovered it subsequently fails.
  void _observeAuthorization(
    GhostfolioProfile profile,
    int session,
    int financial,
  ) {
    _verifyRead(session, financial);
    final previous = _authorizationProfile;
    if (previous == null) {
      _authorizationProfile = profile;
      return;
    }
    traceFinancialContextChange(
      previous,
      profile,
      stage: 'shell-authorization',
      attempt: _authorizationRecoveries + 1,
    );
    if (sameReadAuthorization(previous, profile)) return;

    final identityChanged = previous.id != profile.id;
    final stopRecovery =
        identityChanged ||
        _authorizationRecoveries >= _contextRetryDelays.length;
    setState(() {
      if (!identityChanged) _authorizationProfile = profile;
      _financialProfile = null;
      _authorizationRevision++;
      _financialRevision++;
      _pnlRevision++;
      _lastSnapshot = null;
      _gestureSnapshot = null;
      _gestureAllocations = null;
      _gestureGoals = null;
      _accountId = null;
      _accountName = null;
      _goalsAccountId = null;
      _accountsFuture = null;
      _accountsRevision++;
      // Goals must not race the recovery snapshot with another profile read.
      _goalsRevision++;
      _goalsData = null;
      if (stopRecovery) {
        // Do not loop indefinitely if the server alternates authorizations.
        // Leave the previous context inaccessible until an explicit retry.
        _snapshotRevision++;
        _snapshotPending = false;
        _authorizationRecoveries = 0;
        _goalsRequested = false;
        _allocationsRequested = false;
        _allocationsData = null;
        if (_navigation.section != _Section.settings) {
          _navigation = _ShellNavigation(isGhostfolioNg: widget.isGhostfolioNg);
        }
        _data = Future<_Snapshot>.error(
          PortfolioApiException(
            'Financial context changed during loading. Refresh and try again.',
            kind: identityChanged
                ? PortfolioFailureKind.identityChanged
                : PortfolioFailureKind.contextChanged,
          ),
        );
        _data.ignore();
      } else {
        _refresh(
          authorizationRecoveries: _authorizationRecoveries + 1,
          delay: _contextRetryDelays[_authorizationRecoveries],
        );
      }
    });
    if (identityChanged) {
      widget.onSignOut().ignore();
      throw const PortfolioApiException(
        'Financial read identity changed',
        kind: PortfolioFailureKind.identityChanged,
      );
    }
    final revision = _authorizationRevision;
    final shellRoute = ModalRoute.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_currentSession(session) || revision != _authorizationRevision) {
        return;
      }
      _menuController.close();
      if (shellRoute != null && shellRoute.isActive) {
        shellRoute.navigator?.popUntil((route) => route == shellRoute);
      }
    });
    _verifyRead(session, financial);
  }

  bool _currentSession(int revision) =>
      mounted &&
      revision == _sessionRevision &&
      (widget.sessionLease?.isValid ?? true);

  void _verifyRead(int session, int financial, {int? snapshot}) {
    if (!_currentSession(session) ||
        financial != _financialRevision ||
        snapshot != null && snapshot != _snapshotRevision) {
      throw const PortfolioApiException(
        'Financial read superseded',
        kind: PortfolioFailureKind.readSuperseded,
      );
    }
  }

  Future<_Snapshot> _fetch({
    required bool enriched,
    FinancialRead<PortfolioSnapshot>? verifiedDetails,
  }) async {
    final api = widget.client ?? PortfolioClient();
    final serverUrl = widget.serverUrl;
    final jwt = widget.jwt;
    final accountId = _accountId;
    final requestedRange = _range;
    final sessionRevision = _sessionRevision;
    final financialRevision = _financialRevision;
    final snapshotRevision = _snapshotRevision;
    var reusableDetails = verifiedDetails;

    final read = await readFinancialContext(
      retryDelays: _contextRetryDelays,
      onProfileObserved: (profile) {
        _verifyRead(
          sessionRevision,
          financialRevision,
          snapshot: snapshotRevision,
        );
        _observeAuthorization(profile, sessionRevision, financialRevision);
      },
      readProfile: () {
        _verifyRead(
          sessionRevision,
          financialRevision,
          snapshot: snapshotRevision,
        );
        return api.getProfile(serverUrl: serverUrl, jwt: jwt);
      },
      readData: (profile) async {
        final range =
            (widget.viewPreferences?.zenEnabled(profile.isZenView) ??
                profile.isZenView)
            ? 'max'
            : requestedRange;
        // A context retry must use fresh details, not the previous attempt's
        // reusable allocation snapshot.
        final cached = reusableDetails;
        reusableDetails = null;
        final details =
            cached != null && sameFinancialContext(profile, cached.profile)
            ? cached.data
            : enriched
            ? await api.getAllocationDetails(
                serverUrl: serverUrl,
                jwt: jwt,
                accountId: accountId,
              )
            : accountId == null
            ? await api.getDetails(serverUrl: serverUrl, jwt: jwt)
            : await api.getDetailsForAccount(
                serverUrl: serverUrl,
                jwt: jwt,
                accountId: accountId,
              );

        _verifyRead(
          sessionRevision,
          financialRevision,
          snapshot: snapshotRevision,
        );
        PortfolioHistory? history;
        PortfolioDisplayFailure? historyIssue;

        try {
          history = accountId == null
              ? await api.getHistory(
                  serverUrl: serverUrl,
                  jwt: jwt,
                  range: range,
                )
              : await api.getHistoryForAccount(
                  serverUrl: serverUrl,
                  jwt: jwt,
                  accountId: accountId,
                  range: range,
                );
        } catch (error) {
          historyIssue = PortfolioDisplayFailure.from(error);
        }

        return (
          details: details,
          history: history,
          historyIssue: historyIssue,
          range: range,
        );
      },
    );

    _verifyRead(sessionRevision, financialRevision, snapshot: snapshotRevision);
    return _Snapshot(
      read.profile,
      read.data.details,
      read.data.history,
      read.data.historyIssue,
      accountId: accountId,
      sessionRevision: sessionRevision,
      range: read.data.range,
    );
  }

  void _refresh({
    FinancialRead<PortfolioSnapshot>? verifiedDetails,
    int authorizationRecoveries = 0,
    Duration delay = Duration.zero,
  }) {
    _authorizationRecoveries = authorizationRecoveries;
    _snapshotRevision++;
    _snapshotPending = true;
    final revision = _snapshotRevision;
    final enriched = _allocationsRequested;

    final session = _sessionRevision;
    _data = (() async {
      if (delay > Duration.zero) {
        await Future<void>.delayed(delay);
        if (!_currentSession(session) || revision != _snapshotRevision) {
          throw const PortfolioApiException(
            'Financial read superseded',
            kind: PortfolioFailureKind.readSuperseded,
          );
        }
      }
      return _fetch(enriched: enriched, verifiedDetails: verifiedDetails);
    })();

    if (enriched) {
      final allocation = _data.then(
        (snapshot) =>
            FinancialRead(profile: snapshot.profile, data: snapshot.details),
      );
      _allocationsData = allocation;
      allocation.then<void>(
        (_) {},
        onError: (Object error, StackTrace trace) {},
      );
    }

    _data.then<void>(
      (snapshot) {
        if (!_currentSession(session) || revision != _snapshotRevision) return;
        setState(() {
          _snapshotPending = false;
          _authorizationRecoveries = 0;
          _lastSnapshot = snapshot;
          _acceptFinancialContext(snapshot.profile, source: 'snapshot');
          if (_goalsRequested && _goalsData == null) {
            _invalidateGoals();
          }
        });
      },
      onError: (Object error, StackTrace trace) {
        if (revision == _snapshotRevision) {
          _snapshotPending = false;
          _authorizationRecoveries = 0;
        }
      },
    );
  }

  Future<FinancialRead<PortfolioSnapshot>> _requestAllocations() {
    final session = _sessionRevision;
    final snapshotRevision = _snapshotRevision;
    final financialRevision = _financialRevision;
    final range = _navigation.zen ? 'max' : _range;
    final accountId = _accountId;
    final api = widget.client ?? PortfolioClient();
    final serverUrl = widget.serverUrl;
    final jwt = widget.jwt;

    final future = readFinancialContext(
      onProfileObserved: (profile) {
        _verifyRead(session, financialRevision, snapshot: snapshotRevision);
        _observeAuthorization(profile, session, financialRevision);
      },
      readProfile: () {
        _verifyRead(session, financialRevision, snapshot: snapshotRevision);
        return api.getProfile(serverUrl: serverUrl, jwt: jwt);
      },
      readData: (_) => api.getAllocationDetails(
        serverUrl: serverUrl,
        jwt: jwt,
        accountId: accountId,
      ),
    );

    _allocationsData = future;

    future.then<void>((read) async {
      if (_snapshotPending) {
        try {
          await _data;
        } catch (_) {
          return;
        }
      }
      if (!mounted ||
          !_currentSession(session) ||
          financialRevision != _financialRevision ||
          snapshotRevision != _snapshotRevision ||
          accountId != _accountId ||
          !identical(future, _allocationsData)) {
        return;
      }

      final current = _lastSnapshot;
      if (_financialProfile != null &&
          !sameFinancialContext(_financialProfile!, read.profile)) {
        setState(() {
          _acceptFinancialContext(read.profile, source: 'allocations');
          // Reuse verified details, but never combine them with old history.
          _refresh(verifiedDetails: read);
        });
        return;
      }

      if (widget.isGhostfolioNg &&
          _financialProfile != null &&
          !sameTargetsContext(_financialProfile!, read.profile)) {
        setState(() {
          _acceptFinancialContext(read.profile, source: 'allocations');
        });
      }

      if (current != null &&
          current.accountId == accountId &&
          current.sessionRevision == session &&
          current.range == range &&
          sameFinancialContext(current.profile, read.profile)) {
        setState(() {
          _data = Future.value(
            _Snapshot(
              read.profile,
              read.data,
              current.history,
              current.historyIssue,
              accountId: accountId,
              sessionRevision: session,
              range: range,
            ),
          );
        });
      }
    }, onError: (Object error, StackTrace trace) {});

    return future;
  }

  void _selectSubsection(_Section section, int index) {
    setState(() {
      _navigation.selectSubsection(section, index);
      final destination = _navigation.destinationsFor(section)[index];

      if (destination == _Destination.allocations && !_allocationsRequested) {
        _allocationsRequested = true;
        _requestAllocations();
      }

      if (destination == _Destination.goals && !_goalsRequested) {
        _goalsRequested = true;
        _requestGoals();
      }
    });
  }

  Future<FinancialRead<PortfolioTargetsData>> _requestGoals() {
    final session = _sessionRevision;
    final revision = ++_goalsRevision;
    final financial = _financialRevision;
    final accountId = _goalsAccountId;
    final service = PortfolioTargetsService(widget.client ?? PortfolioClient());

    void ensureCurrent() {
      if (!_currentSession(session) ||
          revision != _goalsRevision ||
          financial != _financialRevision ||
          !widget.isGhostfolioNg ||
          !_navigation.showTargets) {
        throw const PortfolioApiException('Goals read superseded');
      }
    }

    final request = service
        .load(
          serverUrl: widget.serverUrl,
          jwt: widget.jwt,
          accountId: accountId,
          ensureCurrent: ensureCurrent,
          onProfileObserved: (profile) {
            ensureCurrent();
            _observeAuthorization(profile, session, financial);
          },
        )
        .then((read) {
          ensureCurrent();
          return read;
        });

    _goalsData = request;

    request.then<void>((read) {
      if (!_currentSession(session) ||
          revision != _goalsRevision ||
          !identical(request, _goalsData)) {
        return;
      }

      setState(() {
        _goalsAccountId = read.data.accountId;
        _acceptFinancialContext(read.profile, source: 'goals');
      });
    }, onError: (Object error, StackTrace trace) {});

    return request;
  }

  void _invalidateGoals() {
    if (!widget.isGhostfolioNg ||
        !_navigation.showTargets ||
        !_goalsRequested) {
      return;
    }
    _gestureGoals = null;
    _requestGoals();
  }

  void _refreshGoals() {
    if (!mounted || !widget.isGhostfolioNg || !_navigation.showTargets) {
      return;
    }
    setState(() {
      _requestGoals();
    });
  }

  void _changeGoalsAccount(String? accountId) {
    if (!mounted ||
        !widget.isGhostfolioNg ||
        !_navigation.showTargets ||
        accountId == _goalsAccountId) {
      return;
    }

    setState(() {
      _goalsAccountId = accountId;
      _gestureGoals = null;
      _requestGoals();
    });
  }

  Future<void> _refreshGoalsFromGesture() async {
    if (!mounted || !widget.isGhostfolioNg || !_navigation.showTargets) {
      return;
    }

    if (_gestureGoals != null && identical(_gestureGoals, _goalsData)) {
      try {
        await _gestureGoals;
      } catch (_) {
        // The Goals page displays the request error.
      }
      return;
    }

    late Future<FinancialRead<PortfolioTargetsData>> request;

    setState(() {
      request = _requestGoals();
      _gestureGoals = request;
    });

    try {
      await request;
    } catch (_) {
      // The Goals page displays the request error.
    } finally {
      if (mounted && identical(_gestureGoals, request)) {
        setState(() => _gestureGoals = null);
      }
    }
  }

  void _refreshAllocations() => setState(() {
    _requestAllocations();
  });

  Future<void> _refreshAllocationsFromGesture() async {
    if (!mounted) return;

    if (_gestureAllocations != null &&
        identical(_gestureAllocations, _allocationsData)) {
      try {
        await _gestureAllocations;
      } catch (_) {
        // The page displays the request error.
      }
      return;
    }

    late Future<FinancialRead<PortfolioSnapshot>> request;

    setState(() {
      request = _requestAllocations();
      _gestureAllocations = request;
    });

    try {
      await request;
    } catch (_) {
      // The page displays the request error.
    } finally {
      if (mounted && identical(_gestureAllocations, request)) {
        setState(() => _gestureAllocations = null);
      }
    }
  }

  // PnL has its own unfiltered MAX history. Never use the Dashboard range
  // or its account-filtered snapshot for a portfolio-wide calendar.
  Future<FinancialRead<T>> _readPnl<T>(
    Future<T> Function(
      PortfolioPnlService service,
      GhostfolioProfile profile,
      String serverUrl,
      String jwt,
    )
    readData,
  ) async {
    final session = _sessionRevision;
    final financial = _financialRevision;
    final revision = _pnlRevision;
    final serverUrl = widget.serverUrl;
    final jwt = widget.jwt;
    final client = widget.client ?? PortfolioClient();
    final service = PortfolioPnlService(client);

    void ensureCurrent() {
      _verifyRead(session, financial);
      if (revision != _pnlRevision ||
          !widget.isGhostfolioNg ||
          !_navigation.showPnl ||
          _navigation.zen) {
        throw const PortfolioApiException(
          'PnL read superseded',
          kind: PortfolioFailureKind.readSuperseded,
        );
      }
    }

    final read = await readFinancialContext<T>(
      readProfile: () async {
        ensureCurrent();
        final profile = await client.getProfile(serverUrl: serverUrl, jwt: jwt);
        ensureCurrent();
        return profile;
      },
      onProfileObserved: (profile) {
        ensureCurrent();
        _observeAuthorization(profile, session, financial);
        // Currency/method changes are invalidation boundaries even when the
        // subsequent endpoint fails. Do not retain old monetary calendar data.
        final previous = _financialProfile;
        if (previous != null && !sameFinancialContext(previous, profile)) {
          setState(() => _acceptFinancialContext(profile, source: 'pnl'));
          ensureCurrent();
        }
      },
      readData: (profile) {
        ensureCurrent();
        return readData(service, profile, serverUrl, jwt);
      },
      retryDelays: _contextRetryDelays,
    );
    ensureCurrent();
    setState(() => _acceptFinancialContext(read.profile, source: 'pnl'));
    ensureCurrent();
    return read;
  }

  Future<FinancialRead<PortfolioHistory?>> _loadPnlHistory() => _readPnl((
    service,
    profile,
    server,
    jwt,
  ) async {
    final history = await service.history(
      profile: profile,
      serverUrl: server,
      jwt: jwt,
    );
    if (history == null || !_presentationEnabled(profile)) return history;
    return PortfolioHistory(
      [
        for (final point in history.points)
          PortfolioPoint(date: point.date, calendarDate: point.calendarDate),
      ],
      dateOfFirstActivity: history.dateOfFirstActivity,
      hasErrors: history.hasErrors,
    );
  });

  Future<FinancialRead<Map<DateTime, double?>?>> _loadPnlDaily(
    PnlPeriod period,
  ) => _readPnl((service, profile, server, jwt) async {
    if (_presentationEnabled(profile)) return null;
    return service.daily(
      profile: profile,
      serverUrl: server,
      jwt: jwt,
      period: period,
    );
  });

  Future<FinancialRead<Map<PnlPeriod, double?>?>> _loadPnlPercentages(
    List<PnlPeriod> periods,
  ) => _readPnl(
    (service, profile, server, jwt) => service.percentages(
      profile: profile,
      serverUrl: server,
      jwt: jwt,
      periods: periods,
    ),
  );

  void _changeRange(String range) {
    if (_navigation.zen || range == _range) return;
    setState(() {
      _range = range;
      _refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_menuOpen && !_navigation.canGoBack,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_menuOpen) {
          _menuController.close();
        } else if (_navigation.canGoBack) {
          setState(_navigation.goBack);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const AppVersionTitle(),
          actions: [
            if (_navigation.section != _Section.settings &&
                _navigation.destination != _Destination.goals &&
                _navigation.destination != _Destination.pnl &&
                _navigation.destination != _Destination.markets)
              IconButton(
                tooltip: AppLocalizations.of(context)!.accountSelect,
                icon: const Icon(Icons.filter_list),
                onPressed: _openAccountSelector,
              ),
            _mainMenu(),
          ],
        ),
        body: SafeArea(
          child: FutureBuilder<_Snapshot>(
            key: ValueKey(
              'portfolio-snapshot-$_sessionRevision:$_authorizationRevision',
            ),
            future: _data,
            builder: (context, snapshot) {
              final loading = snapshot.connectionState != ConnectionState.done;

              if (!loading && snapshot.hasData) {
                _lastSnapshot = snapshot.requireData;
              }

              final displayData = !loading && snapshot.hasData
                  ? snapshot.requireData
                  : _lastSnapshot;

              if (loading &&
                  displayData == null &&
                  _navigation.section != _Section.settings &&
                  _navigation.section != _Section.dashboard) {
                return const Center(child: CircularProgressIndicator());
              }

              if (snapshot.hasError &&
                  displayData == null &&
                  _navigation.section != _Section.settings &&
                  _navigation.section != _Section.dashboard) {
                final message = PortfolioDisplayFailure.from(snapshot.error)
                    .message(AppLocalizations.of(context)!);

                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(message, textAlign: TextAlign.center),
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed: () => setState(_refresh),
                          child: Text(
                            AppLocalizations.of(context)!.commonRetry,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final data = displayData;

              final showContentOverlay =
                  _navigation.section != _Section.settings &&
                  _navigation.destination != _Destination.goals &&
                  _navigation.destination != _Destination.pnl &&
                  _navigation.destination != _Destination.markets &&
                  ((loading &&
                          (displayData == null ||
                              !identical(_gestureSnapshot, _data))) ||
                      snapshot.hasError);

              final contentOverlay = showContentOverlay
                  ? ColoredBox(
                      color: Theme.of(context).colorScheme.surface,
                      child: Center(
                        child: snapshot.hasError
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.cloud_off_outlined),
                                  const SizedBox(height: 12),
                                  Text(
                                    data == null
                                        ? PortfolioDisplayFailure.from(
                                            snapshot.error,
                                          ).message(
                                            AppLocalizations.of(context)!,
                                          )
                                        : AppLocalizations.of(context)!
                                              .portfolioUpdateFailed,
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton(
                                    onPressed: () => setState(_refresh),
                                    child: Text(
                                      AppLocalizations.of(context)!.commonRetry,
                                    ),
                                  ),
                                ],
                              )
                            : const CircularProgressIndicator(),
                      ),
                    )
                  : null;

              return Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: IndexedStack(
                        key: ValueKey(
                          'section-pages-$_sessionRevision:$_authorizationRevision',
                        ),
                        index: _navigation.section.index,
                        children: [
                          for (final section in _Section.values)
                            _SectionPages(
                              key: ValueKey((
                                section,
                                _navigation.destinationsFor(section).length,
                                section == _Section.dashboard &&
                                    _navigation.showPnl,
                                _navigation.zen,
                              )),
                              section: section,
                              destinations: _navigation.destinationsFor(
                                section,
                              ),
                              selectedIndex: _navigation.indexFor(section),
                              active: _navigation.section == section,
                              contentOverlay: _navigation.section == section
                                  ? contentOverlay
                                  : null,
                              onChanged: (index) =>
                                  _selectSubsection(section, index),
                              pageBuilder: (destination) {
                                if (data == null &&
                                    section != _Section.settings &&
                                    destination != _Destination.markets) {
                                  return const SizedBox.shrink();
                                }
                                return switch (destination) {
                                  _Destination.overview => _overview(data!),
                                  _Destination.investedEarned =>
                                    _investedEarned(data!),
                                  _Destination.allocations =>
                                    AllocationsPage.verified(
                                      presentation: _presentationEnabled(
                                        data!.profile,
                                      ),
                                      verifiedFuture: _allocationsData!,
                                      parentHasError: snapshot.hasError,
                                      accountName: _accountName,
                                      contextRevision:
                                          '$_sessionRevision:${_accountId ?? 'all'}',
                                      onRetry: _refreshAllocations,
                                      onRefresh: _refreshAllocationsFromGesture,
                                      refreshingFromGesture: identical(
                                        _gestureAllocations,
                                        _allocationsData,
                                      ),
                                    ),
                                  _Destination.pnl => PortfolioPnlPage(
                                    presentation: _presentationEnabled(
                                      data!.profile,
                                    ),
                                    revision: _pnlRevision,
                                    active:
                                        _navigation.destination ==
                                        _Destination.pnl,
                                    loadHistory: _loadPnlHistory,
                                    loadDaily: _loadPnlDaily,
                                    loadPercentages: _loadPnlPercentages,
                                  ),
                                  _Destination.markets => MarketsPage(
                                    serverUrl: widget.serverUrl,
                                    jwt: widget.jwt,
                                    isGhostfolioNg: widget.isGhostfolioNg,
                                    active:
                                        _navigation.destination ==
                                        _Destination.markets,
                                    hideSentiment: _navigation.zen,
                                    sessionRevision: _sessionRevision,
                                    client: widget.client,
                                    sessionLease: widget.sessionLease,
                                    sentimentContext: (
                                      _financialProfile?.isZenView,
                                      _financialProfile?.hideFearAndGreedIndex,
                                      _financialProfile?.permissions.contains(
                                        'readMarketDataOfMarkets',
                                      ),
                                    ),
                                  ),
                                  _Destination.goals => PortfolioTargetsPage(
                                    presentation: _presentationEnabled(
                                      data!.profile,
                                    ),
                                    future: _goalsData!,
                                    contextRevision:
                                        '$_sessionRevision:${_goalsAccountId ?? 'all'}',
                                    onRetry: _refreshGoals,
                                    onAccountChanged: _changeGoalsAccount,
                                    onRefresh: _refreshGoalsFromGesture,
                                    refreshingFromGesture: identical(
                                      _gestureGoals,
                                      _goalsData,
                                    ),
                                  ),
                                  _Destination.holdings => _holdings(data!),
                                  _Destination.accounts => AccountsPage(
                                    presentation: _presentationEnabled(
                                      data!.profile,
                                    ),
                                    serverUrl: widget.serverUrl,
                                    jwt: widget.jwt,
                                    baseCurrency:
                                        data.profile.baseCurrency ?? '',
                                    client: widget.client,
                                    embedded: true,
                                    profile: data.profile,
                                    sessionLease: widget.sessionLease,
                                    onAccountChanged: _onAccountChanged,
                                    loadCatalog: _reloadAccountsCatalog,
                                    sharedCatalog: _accountsFuture,
                                    refreshRevision: _accountsRevision,
                                    accountService: widget.accountService,
                                    cashService: widget.cashService,
                                    balanceService: widget.balanceService,
                                    isGhostfolioNg: widget.isGhostfolioNg,
                                  ),
                                  _Destination.activity => ActivityFeed(
                                    presentation: _presentationEnabled(
                                      data!.profile,
                                    ),
                                    key: _activityKey,
                                    enableAssetFilter: true,
                                    baseCurrency:
                                        data.profile.baseCurrency ?? '',
                                    serverUrl: widget.serverUrl,
                                    jwt: widget.jwt,
                                    client: widget.client,
                                    profile: data.profile,
                                    isGhostfolioNg: widget.isGhostfolioNg,
                                    sessionLease: widget.sessionLease,
                                    active:
                                        _navigation.destination ==
                                        _Destination.activity,
                                    accountId: _accountId,
                                    portfolioHoldings: data.details.holdings,
                                  ),
                                  _Destination.preferences => _settings(data),
                                  _Destination.about =>
                                    const SpookyfolioAboutPage(embedded: true),
                                };
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _mainMenu() => MenuAnchor(
    controller: _menuController,
    onOpen: () => setState(() => _menuOpen = true),
    onClose: () => setState(() => _menuOpen = false),
    menuChildren: [
      for (final section in _Section.values)
        MenuItemButton(
          key: ValueKey('section-${section.name}'),
          leadingIcon: Icon(section.icon),
          trailingIcon: _navigation.section == section
              ? const Icon(Icons.check)
              : null,
          style: _navigation.section == section
              ? ButtonStyle(
                  backgroundColor: WidgetStatePropertyAll(
                    Theme.of(context).colorScheme.secondaryContainer,
                  ),
                )
              : null,
          onPressed: () => setState(() => _navigation.selectSection(section)),
          child: Text(section.localizedLabel(context)),
        ),
    ],
    builder: (context, controller, child) => IconButton(
      key: const ValueKey('main-navigation'),
      tooltip: AppLocalizations.of(context)!.navigationMenu,
      icon: const Icon(Icons.more_vert),
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
    ),
  );

  Future<FinancialRead<PortfolioAccountsCatalog>> _reloadAccountsCatalog() {
    _accountsRequested = true;
    final api = widget.client ?? PortfolioClient();
    final server = widget.serverUrl;
    final jwt = widget.jwt;

    final session = _sessionRevision;
    final financialRevision = _financialRevision;
    late final Future<FinancialRead<PortfolioAccountsCatalog>> request;
    request = readFinancialContext(
      onProfileObserved: (profile) {
        _verifyRead(session, financialRevision);
        if (!identical(request, _accountsFuture)) {
          throw const PortfolioApiException(
            'Financial read superseded',
            kind: PortfolioFailureKind.readSuperseded,
          );
        }
        _observeAuthorization(profile, session, financialRevision);
      },
      readProfile: () {
        _verifyRead(session, financialRevision);
        return api.getProfile(serverUrl: server, jwt: jwt);
      },
      readData: (_) => api.getAccountsCatalog(serverUrl: server, jwt: jwt),
    );
    _accountsFuture = request;
    request.then<void>((read) {
      if (!_currentSession(session) ||
          financialRevision != _financialRevision ||
          !identical(request, _accountsFuture)) {
        return;
      }
      setState(() => _acceptFinancialContext(read.profile, source: 'accounts'));
    }, onError: (Object error, StackTrace trace) {});
    return request;
  }

  Future<void> _openAccountSelector() async {
    if (!mounted || !(widget.sessionLease?.isValid ?? true)) return;
    final sessionRevision = _sessionRevision;
    final authorizationRevision = _authorizationRevision;
    _accountsFuture ??= _reloadAccountsCatalog();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, updateSheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
            ),
            child: FutureBuilder<FinancialRead<PortfolioAccountsCatalog>>(
              future: _accountsFuture,
              builder: (sheetContext, snapshot) {
                if (authorizationRevision != _authorizationRevision) {
                  return const SizedBox.shrink();
                }
                if (!snapshot.hasData) {
                  if (snapshot.hasError) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            AppLocalizations.of(sheetContext)!
                                .portfolioAccountsUnavailable,
                          ),
                          TextButton(
                            onPressed: () => updateSheet(() {
                              _reloadAccountsCatalog();
                            }),
                            child: Text(
                              AppLocalizations.of(sheetContext)!.commonRetry,
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  return const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final accounts = snapshot.requireData.data.accounts;
                return ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  children: [
                    ListTile(
                      title: Text(
                        AppLocalizations.of(sheetContext)!.accountSelect,
                      ),
                    ),
                    ListTile(
                      title: Text(
                        AppLocalizations.of(sheetContext)!.accountAll,
                      ),
                      leading: Icon(
                        _accountId == null
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                      ),
                      onTap: () => _chooseAccount(
                        null,
                        null,
                        sheetContext,
                        sessionRevision,
                        authorizationRevision,
                      ),
                    ),
                    for (final account in accounts)
                      ListTile(
                        title: Text(account.name),
                        subtitle: Text(
                          [
                            if (account.platformName != null)
                              account.platformName!,
                            account.currency,
                          ].join(' · '),
                        ),
                        leading: Icon(
                          _accountId == account.id
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                        ),
                        onTap: () => _chooseAccount(
                          account.id,
                          account.name,
                          sheetContext,
                          sessionRevision,
                          authorizationRevision,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  void _onAccountChanged(AccountMutationResult result) {
    if (!mounted) return;
    setState(() {
      // Accounts has already published its replacement catalog request.
      // Keep that Future shared with the selector and context coordinator.
      if (_accountId == result.id) {
        if (result.operation == 'delete' || result.operation == 'reconcile') {
          _accountId = null;
          _accountName = null;
        } else if (result.operation == 'update') {
          _accountName = result.name;
        }
      }
      _pnlRevision++;
      _refresh();
      _invalidateGoals();
    });
  }

  void _chooseAccount(
    String? id,
    String? name,
    BuildContext sheetContext,
    int sessionRevision,
    int authorizationRevision,
  ) {
    Navigator.of(sheetContext).pop();
    if (!_currentSession(sessionRevision) ||
        authorizationRevision != _authorizationRevision ||
        id == _accountId) {
      return;
    }
    setState(() {
      _accountId = id;
      _accountName = name;
      _refresh();
    });
  }

  bool _presentationEnabled(GhostfolioProfile profile) =>
      widget.viewPreferences?.presentationEnabled(profile.isRestrictedView) ??
      profile.isRestrictedView;

  Widget _overview(_Snapshot data) {
    final presentation = _presentationEnabled(data.profile);
    final history = data.history;
    final currency = data.profile.baseCurrency ?? '';
    final value = history?.portfolioValue;
    final delta = history?.changeWithCurrencyEffect;
    final performance =
        history?.returnPercentageWithCurrencyEffect ??
        data.details.netPerformancePercentage;
    final method = data.profile.performanceCalculationType;
    final returnPointCount =
        history?.points
            .where((point) => point.returnWithCurrencyEffect != null)
            .length ??
        0;
    final list = ListView(
      key: const ValueKey('overview-page'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      children: [
        if (_accountName != null) ...[
          Text(
            AppLocalizations.of(context)!.portfolioAccountLabel(_accountName!),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 10),
        ],
        Text(AppLocalizations.of(context)!.portfolioValue),
        const SizedBox(height: 4),
        Text(
          presentation ? '••••••' : _money(context, value, currency),
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 5),
        Text(
          '${_percentage(context, performance)}  ·  ${method == null ? AppLocalizations.of(context)!.portfolioReturnFx : AppLocalizations.of(context)!.portfolioMethodFx(method)}',
          style: TextStyle(color: Theme.of(context).colorScheme.primary),
        ),
        const SizedBox(height: 18),
        if (!_navigation.zen) _rangeSelector(),
        const SizedBox(height: 14),
        if (data.historyIssue != null)
          Text(
            data.historyIssue!.message(
              AppLocalizations.of(context)!,
              history: true,
            ),
          )
        else if (returnPointCount < 2)
          SizedBox(
            height: 180,
            child: Center(
              child: Text(AppLocalizations.of(context)!.chartNoReturnHistory),
            ),
          )
        else
          InteractiveReturnChart(
            points: history!.points,
            contextRevision:
                '$_sessionRevision:${_accountId ?? 'all'}:${data.range}:$_snapshotRevision',
          ),
        const SizedBox(height: 22),
        Text(
          AppLocalizations.of(context)!.portfolioAtGlance,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - 8) / 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _tile(
                  AppLocalizations.of(context)!.portfolioChangeFx,
                  presentation ? '••••••' : _money(context, delta, currency),
                  width,
                ),
                _tile(
                  AppLocalizations.of(context)!.portfolioReturnFx,
                  _percentage(context, performance),
                  width,
                ),
                if (data.details.investedValue != null)
                  _tile(
                    AppLocalizations.of(context)!.portfolioInvested,
                    presentation
                        ? '••••••'
                        : _money(context, data.details.investedValue, currency),
                    width,
                  ),
                if (data.details.cash != null)
                  _tile(
                    AppLocalizations.of(context)!.portfolioCash,
                    presentation
                        ? '••••••'
                        : _money(context, data.details.cash, currency),
                    width,
                  ),
              ],
            );
          },
        ),
      ],
    );

    return RefreshIndicator(
      key: const ValueKey('overview-pull-refresh'),
      onRefresh: _refreshPortfolioFromGesture,
      child: list,
    );
  }

  String _localizedRange(String range) {
    final l10n = AppLocalizations.of(context)!;
    return switch (range) {
      '1d' => l10n.rangeDay,
      'wtd' => l10n.rangeWeekToDate,
      'mtd' => l10n.rangeMonthToDate,
      'ytd' => l10n.rangeYearToDate,
      '1y' => l10n.rangeOneYear,
      '5y' => l10n.rangeFiveYears,
      'max' => l10n.rangeMaximum,
      _ => range.toUpperCase(),
    };
  }

  Widget _rangeSelector() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final range in _ranges)
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: ChoiceChip(
              label: Text(_localizedRange(range)),
              selected: _range == range,
              onSelected: (_) => _changeRange(range),
            ),
          ),
      ],
    ),
  );

  Widget _investedEarned(_Snapshot data) => RefreshIndicator(
    key: const ValueKey('invested-earned-pull-refresh'),
    onRefresh: _refreshPortfolioFromGesture,
    child: ListView(
      key: const ValueKey('invested-earned-page'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      children: [
        Text(
          AppLocalizations.of(context)!.navigationInvestedEarned,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (_accountName != null)
          Text(
            AppLocalizations.of(context)!.portfolioAccountLabel(_accountName!),
          ),
        const SizedBox(height: 12),
        if (!_navigation.zen) _rangeSelector(),
        const SizedBox(height: 14),
        if (data.historyIssue != null)
          Text(
            data.historyIssue!.message(
              AppLocalizations.of(context)!,
              history: true,
            ),
          )
        else if (data.history == null)
          Text(AppLocalizations.of(context)!.chartNoMonetaryHistory)
        else
          InteractiveInvestedEarnedChart(
            presentation: _presentationEnabled(data.profile),
            history: data.history!,
            baseCurrency: data.profile.baseCurrency,
            contextRevision:
                '$_sessionRevision:${_accountId ?? 'all'}:${data.range}',
          ),
      ],
    ),
  );

  Widget _tile(String label, String value, double width) {
    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 7),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _refreshPortfolioFromGesture() async {
    if (!mounted) return;

    if (!_snapshotPending) {
      setState(() {
        _pnlRevision++;
        _refresh();
        _gestureSnapshot = _data;
      });
    }

    final request = _data;

    try {
      await request;
    } catch (_) {
      // The snapshot FutureBuilder handles request errors.
    } finally {
      if (identical(_gestureSnapshot, request)) {
        _gestureSnapshot = null;
      }
    }
  }

  Widget _holdings(_Snapshot data) => HoldingsPage(
    presentation: _presentationEnabled(data.profile),
    holdings: data.details.holdings,
    financialProfile: data.profile,
    baseCurrency: data.profile.baseCurrency ?? '',
    serverUrl: widget.serverUrl,
    jwt: widget.jwt,
    client: widget.client,
    accountFiltered: _accountId != null,
    onRefresh: _refreshPortfolioFromGesture,
  );

  bool _savingSharedSettings = false;

  Future<void> _saveSharedSettings(Map<String, Object?> settings) async {
    if (_savingSharedSettings) return;
    final profile = _financialProfile;
    if (profile == null ||
        !profile.permissions.contains('updateUserSettings')) {
      return;
    }
    final session = _sessionRevision;
    final api = widget.client ?? PortfolioClient();
    final server = widget.serverUrl;
    final jwt = widget.jwt;
    setState(() => _savingSharedSettings = true);
    try {
      await api.updateUserSettings(
        serverUrl: server,
        jwt: jwt,
        settings: settings,
      );
      if (!_currentSession(session)) return;
      final updated = await api.getProfile(serverUrl: server, jwt: jwt);
      if (!_currentSession(session) || updated.id != profile.id) return;
      setState(() {
        final changed = !sameFinancialContext(profile, updated);
        if (changed) {
          _lastSnapshot = null;
          _gestureSnapshot = null;
          _gestureAllocations = null;
          _gestureGoals = null;
        }
        _acceptFinancialContext(updated, source: 'settings');
        if (!changed) _refresh();
      });
    } catch (_) {
      if (!mounted || !_currentSession(session)) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!.settingsDisplaySaveFailed,
          ),
        ),
      );
      setState(_refresh);
    } finally {
      if (_currentSession(session)) {
        setState(() => _savingSharedSettings = false);
      }
    }
  }

  List<Widget> _visibilitySettings() {
    final preferences = widget.viewPreferences;
    final l10n = AppLocalizations.of(context)!;
    if (!widget.isGhostfolioNg || preferences == null) return const [];
    return [
      SwitchListTile(
        key: const ValueKey('settings-show-pnl'),
        title: Text(l10n.navigationPnl),
        value: preferences.showPnl,
        onChanged: (value) =>
            _saveLocalNavigationPreference(() => preferences.setShowPnl(value)),
      ),
      SwitchListTile(
        key: const ValueKey('settings-show-targets'),
        title: Text(l10n.navigationGoals),
        value: preferences.showTargets,
        onChanged: (value) => _saveLocalNavigationPreference(
          () => preferences.setShowTargets(value),
        ),
      ),
    ];
  }

  Future<void> _saveLocalNavigationPreference(
    Future<void> Function() save,
  ) async {
    try {
      await save();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!.settingsDisplaySaveFailed,
          ),
        ),
      );
    }
  }

  Widget _performanceSettings() {
    final profile = _financialProfile;
    final l10n = AppLocalizations.of(context)!;
    final methods = [
      'ROI',
      'ROAI',
      if (widget.isGhostfolioNg) ...['TWR', 'MWR'],
    ];
    final writable =
        !_savingSharedSettings &&
        (profile?.permissions.contains('updateUserSettings') ?? false);
    return ListTile(
      title: Text(l10n.settingsPerformance),
      subtitle: DropdownButton<String>(
        key: const ValueKey('settings-performance-method'),
        isExpanded: true,
        value: methods.contains(profile?.performanceCalculationType)
            ? profile!.performanceCalculationType
            : null,
        hint: Text(l10n.commonNotSpecified),
        items: [
          for (final method in methods)
            DropdownMenuItem(value: method, child: Text(method)),
        ],
        onChanged: writable
            ? (value) async {
                if (value != null &&
                    value != profile?.performanceCalculationType) {
                  await _saveSharedSettings({
                    'performanceCalculationType': value,
                  });
                }
              }
            : null,
      ),
    );
  }

  Widget _settings(_Snapshot? data) => ListView(
    key: const ValueKey('settings-page'),
    padding: const EdgeInsets.all(20),
    children: [
      Text(
        AppLocalizations.of(context)!.settingsTitle,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 18),
      Text(
        AppLocalizations.of(context)!.settingsAppearance,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final choice in ThemeMode.values)
            ChoiceChip(
              key: ValueKey('theme-${choice.name}'),
              label: Text(switch (choice) {
                ThemeMode.system => AppLocalizations.of(context)!.themeSystem,
                ThemeMode.light => AppLocalizations.of(context)!.themeLight,
                ThemeMode.dark => AppLocalizations.of(context)!.themeDark,
              }),
              selected: widget.themeMode == choice,
              onSelected: widget.onThemeChanged == null
                  ? null
                  : (_) async {
                      try {
                        await widget.onThemeChanged!(choice);
                      } catch (_) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Builder(
                              builder: (snackContext) => Text(
                                AppLocalizations.of(snackContext)!
                                    .settingsThemeSaveFailed,
                              ),
                            ),
                          ),
                        );
                      }
                    },
            ),
        ],
      ),
      const LocalePreferences(),
      _performanceSettings(),
      if (widget.viewPreferences != null)
        ListenableBuilder(
          listenable: widget.viewPreferences!,
          builder: (context, _) {
            final l10n = AppLocalizations.of(context)!;
            final preferences = widget.viewPreferences!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Divider(),
                Text(
                  l10n.settingsDisplay,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final presentation in [true, false])
                  ListTile(
                    key: ValueKey(
                      presentation
                          ? 'settings-presentation-mode'
                          : 'settings-zen-mode',
                    ),
                    title: Text(
                      presentation
                          ? l10n.settingsPresentationMode
                          : l10n.settingsZenMode,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DropdownButton<DisplayPreference>(
                          isExpanded: true,
                          value: presentation
                              ? preferences.presentationChoice
                              : preferences.zenChoice,
                          items: [
                            DropdownMenuItem(
                              value: DisplayPreference.followServer,
                              child: Text(l10n.settingsFollowServer),
                            ),
                            DropdownMenuItem(
                              value: DisplayPreference.enabled,
                              child: Text(l10n.settingsAlwaysEnabled),
                            ),
                            DropdownMenuItem(
                              value: DisplayPreference.disabled,
                              child: Text(l10n.settingsAlwaysDisabled),
                            ),
                          ],
                          onChanged: (value) async {
                            if (value == null) return;
                            try {
                              if (presentation) {
                                await preferences.setPresentationChoice(value);
                              } else {
                                await preferences.setZenChoice(value);
                              }
                            } catch (_) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(l10n.settingsDisplaySaveFailed),
                                ),
                              );
                            }
                          },
                        ),
                        if (presentation
                            ? preferences.presentationChoice ==
                                      DisplayPreference.disabled &&
                                  (_authorizationProfile ?? _financialProfile)
                                          ?.isRestrictedView ==
                                      true
                            : preferences.zenChoice ==
                                      DisplayPreference.disabled &&
                                  (_authorizationProfile ?? _financialProfile)
                                          ?.isZenView ==
                                      true)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              l10n.settingsServerDisplayRestriction,
                              key: ValueKey(
                                presentation
                                    ? 'settings-presentation-restriction'
                                    : 'settings-zen-restriction',
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                ..._visibilitySettings(),
              ],
            );
          },
        )
      else
        ..._visibilitySettings(),
      const Divider(),
      ListTile(
        title: Text(AppLocalizations.of(context)!.settingsServer),
        subtitle: Text(widget.serverUrl),
      ),
      ListTile(
        title: Text(AppLocalizations.of(context)!.settingsEdition),
        subtitle: Text(widget.edition),
      ),
      ListTile(
        title: Text(AppLocalizations.of(context)!.settingsBaseCurrency),
        subtitle: Text(
          data?.profile.baseCurrency ??
              AppLocalizations.of(context)!.commonNotSpecified,
        ),
      ),
      const Divider(),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () async => widget.onSignOut(),
        icon: const Icon(Icons.logout),
        label: Text(AppLocalizations.of(context)!.settingsSignOut),
      ),
    ],
  );
}

class _Snapshot {
  const _Snapshot(
    this.profile,
    this.details,
    this.history,
    this.historyIssue, {
    required this.accountId,
    required this.sessionRevision,
    required this.range,
  });
  final GhostfolioProfile profile;
  final PortfolioSnapshot details;
  final PortfolioHistory? history;
  final PortfolioDisplayFailure? historyIssue;
  final String? accountId;
  final int sessionRevision;
  final String range;
}

String _money(BuildContext context, double? amount, String currency) =>
    DisplayFormat.of(context).money(amount, currency);

String _percentage(BuildContext context, double? ratio) =>
    DisplayFormat.of(context).percent(ratio);

enum _Destination {
  overview(Icons.dashboard_outlined),
  allocations(Icons.pie_chart_outline),
  markets(Icons.public),
  goals(Icons.flag_outlined),
  pnl(Icons.calendar_month_outlined),
  investedEarned(Icons.show_chart),
  holdings(Icons.account_balance_wallet_outlined),
  accounts(Icons.account_balance_outlined),
  activity(Icons.swap_horiz),
  preferences(Icons.settings_outlined),
  about(Icons.info_outline);

  const _Destination(this.icon);

  String localizedLabel(BuildContext context) => switch (this) {
    _Destination.overview => AppLocalizations.of(context)!.navigationOverview,
    _Destination.allocations => AppLocalizations.of(
      context,
    )!.navigationAllocations,
    _Destination.goals => AppLocalizations.of(context)!.navigationGoals,
    _Destination.markets => AppLocalizations.of(context)!.navigationMarkets,
    _Destination.pnl => AppLocalizations.of(context)!.navigationPnl,
    _Destination.investedEarned => AppLocalizations.of(
      context,
    )!.navigationEarnings,
    _Destination.holdings => AppLocalizations.of(context)!.navigationHoldings,
    _Destination.accounts => AppLocalizations.of(context)!.navigationAccounts,
    _Destination.activity => AppLocalizations.of(context)!.navigationActivity,
    _Destination.preferences => AppLocalizations.of(
      context,
    )!.navigationPreferences,
    _Destination.about => AppLocalizations.of(context)!.navigationAbout,
  };
  final IconData icon;
}

enum _Section {
  dashboard(Icons.dashboard_outlined, [
    _Destination.overview,
    _Destination.investedEarned,
    _Destination.allocations,
    _Destination.markets,
  ]),
  portfolio(Icons.account_balance_wallet_outlined, [
    _Destination.holdings,
    _Destination.activity,
    _Destination.accounts,
  ]),
  settings(Icons.settings_outlined, [
    _Destination.preferences,
    _Destination.about,
  ]);

  const _Section(this.icon, this.destinations);

  String localizedLabel(BuildContext context) => switch (this) {
    _Section.dashboard => AppLocalizations.of(context)!.navigationDashboard,
    _Section.portfolio => AppLocalizations.of(context)!.navigationPortfolio,
    _Section.settings => AppLocalizations.of(context)!.settingsTitle,
  };
  final IconData icon;
  final List<_Destination> destinations;
}

/// The sole navigation state: section history and remembered subsection per section.
/// Account selection and performance range deliberately live outside this model.
class _ShellNavigation {
  _ShellNavigation({required this.isGhostfolioNg});

  final bool isGhostfolioNg;
  bool showPnl = true;
  bool showTargets = true;
  bool zen = false;

  void updateZen(bool enabled) {
    if (zen == enabled) return;
    zen = enabled;
    _indices[_Section.dashboard] = 0;
    _indices[_Section.portfolio] = 0;
  }

  void updateVisibility({required bool showPnl, required bool showTargets}) {
    final selected = {
      for (final section in _Section.values)
        section: destinationsFor(section)[indexFor(section)],
    };
    this.showPnl = showPnl;
    this.showTargets = showTargets;
    for (final section in _Section.values) {
      final index = destinationsFor(section).indexOf(selected[section]!);
      _indices[section] = index < 0 ? 0 : index;
    }
  }

  List<_Destination> destinationsFor(_Section section) => switch (section) {
    _Section.dashboard => [
      _Destination.overview,
      if (!zen) _Destination.investedEarned,
      if (isGhostfolioNg && showPnl && !zen) _Destination.pnl,
      _Destination.allocations,
      if (!zen) _Destination.markets,
    ],
    _Section.portfolio => [
      ...section.destinations,
      if (isGhostfolioNg && showTargets) _Destination.goals,
    ],
    _Section.settings => section.destinations,
  };

  _Section section = _Section.dashboard;
  final _indices = <_Section, int>{};
  final _history = <_Section>[];

  int indexFor(_Section section) => _indices[section] ?? 0;
  _Destination get destination => destinationsFor(section)[indexFor(section)];
  bool get canGoBack => _history.isNotEmpty;

  void selectSection(_Section next) {
    if (next == section) return;
    if (next == _Section.dashboard) {
      _history.clear();
    } else {
      _history.add(section);
    }
    section = next;
  }

  void selectSubsection(_Section section, int index) =>
      _indices[section] = index;

  void goBack() => section = _history.removeLast();
}

/// Tab controllers handle gestures only; the shell owns navigation state.
class _SectionPages extends StatefulWidget {
  const _SectionPages({
    super.key,
    required this.section,
    required this.destinations,
    required this.selectedIndex,
    required this.active,
    required this.onChanged,
    required this.pageBuilder,
    this.contentOverlay,
  });

  final _Section section;
  final List<_Destination> destinations;
  final int selectedIndex;
  final bool active;
  final ValueChanged<int> onChanged;
  final Widget Function(_Destination) pageBuilder;
  final Widget? contentOverlay;

  @override
  State<_SectionPages> createState() => _SectionPagesState();
}

class _SectionPagesState extends State<_SectionPages>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: widget.destinations.length,
      initialIndex: widget.selectedIndex,
      vsync: this,
    );
    _tabs.addListener(_onChanged);
  }

  void _onChanged() {
    if (_tabs.index != widget.selectedIndex) widget.onChanged(_tabs.index);
  }

  @override
  void didUpdateWidget(covariant _SectionPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_tabs.index != widget.selectedIndex) _tabs.index = widget.selectedIndex;
  }

  @override
  void dispose() {
    _tabs.removeListener(_onChanged);
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final destinations = widget.destinations;
    Widget page(int index) => _RetainedPage(
      active: widget.active && widget.selectedIndex == index,
      builder: () => widget.pageBuilder(destinations[index]),
    );
    Widget withOverlay(Widget child) => Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (widget.contentOverlay != null)
          Positioned.fill(child: widget.contentOverlay!),
      ],
    );

    if (destinations.length == 1) {
      return withOverlay(page(0));
    }
    return Column(
      children: [
        Expanded(
          child: withOverlay(
            TabBarView(
              key: ValueKey('${widget.section.name}-swipe-pages'),
              controller: _tabs,
              children: [
                for (var index = 0; index < destinations.length; index++)
                  page(index),
              ],
            ),
          ),
        ),
        NavigationBarTheme(
          data: widget.section == _Section.dashboard
              ? NavigationBarTheme.of(context).copyWith(
                  labelTextStyle: WidgetStateProperty.resolveWith((states) {
                    final theme = Theme.of(context);
                    final selected = states.contains(WidgetState.selected);
                    return (theme.textTheme.labelMedium ?? const TextStyle())
                        .copyWith(
                          fontSize: 11,
                          height: 1.0,
                          overflow: TextOverflow.ellipsis,
                          color: selected
                              ? theme.colorScheme.onSurface
                              : theme.colorScheme.onSurfaceVariant,
                        );
                  }),
                )
              : NavigationBarTheme.of(context),
          child: NavigationBar(
            key: ValueKey('subsections-${widget.section.name}'),
            selectedIndex: widget.selectedIndex,
            onDestinationSelected: _tabs.animateTo,
            destinations: [
              for (final destination in destinations)
                NavigationDestination(
                  key: ValueKey('destination-${destination.name}'),
                  icon: Icon(destination.icon),
                  label: destination.localizedLabel(context),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Mount on first selection, then preserve data, scroll position and pagination.
class _RetainedPage extends StatefulWidget {
  const _RetainedPage({required this.active, required this.builder});
  final bool active;
  final Widget Function() builder;

  @override
  State<_RetainedPage> createState() => _RetainedPageState();
}

class _RetainedPageState extends State<_RetainedPage>
    with AutomaticKeepAliveClientMixin {
  late bool _visited;

  @override
  void initState() {
    super.initState();
    _visited = widget.active;
  }

  @override
  void didUpdateWidget(covariant _RetainedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_visited && widget.active) {
      _visited = true;
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _visited ? widget.builder() : const SizedBox.shrink();
  }
}
