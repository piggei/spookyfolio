import 'l10n/generated/app_localizations.dart';
import 'account_balance_l10n.dart';
import 'account_balance_failure.dart';
import 'activity_data_changes.dart';
import 'financial_read_context.dart';
import 'display_format.dart';
import 'holdings_page.dart' show holdingReturnColor;
import 'balance_write_models.dart';
import 'balance_editor_page.dart';
import 'balance_review_page.dart';
import 'cash_models.dart';
import 'cash_client.dart';
import 'balance_management_service.dart';
import 'account_balance_color.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_feed.dart';
import 'account_editor_page.dart';
import 'account_review_page.dart';
import 'account_management_service.dart';
import 'account_write_models.dart';
import 'activity_session_lease.dart';
import 'account_financial_summary.dart';
import 'portfolio_client.dart';
import 'cash_page.dart';
import 'cash_service.dart';

typedef _OverviewRead =
    FinancialRead<
      ({
        PortfolioAccount account,
        PortfolioAccount catalogAccount,
        PortfolioHistory? performance,
        AccountFinancialSummary? summary,
      })
    >;

typedef _BalanceRead =
    FinancialRead<
      ({
        PortfolioAccountBalances balances,
        PortfolioAccount account,
        bool managed,
      })
    >;

class AccountDetailPage extends StatefulWidget {
  const AccountDetailPage({
    super.key,
    required this.account,
    required this.baseCurrency,
    required this.serverUrl,
    required this.jwt,
    this.client,
    this.profile,
    this.sessionLease,
    this.accountService,
    this.isContextValid,
    this.isGhostfolioNg = false,
    this.cashService,
    this.balanceService,
    this.onCashChanged,
  });

  final bool isGhostfolioNg;
  final CashService? cashService;
  final BalanceManagementService? balanceService;
  final VoidCallback? onCashChanged;
  final PortfolioAccount account;
  final String baseCurrency;
  final String serverUrl;
  final String jwt;
  final PortfolioClient? client;
  final GhostfolioProfile? profile;
  final ActivitySessionLease? sessionLease;
  final AccountManagementService? accountService;
  final bool Function()? isContextValid;

  @override
  State<AccountDetailPage> createState() => _AccountDetailPageState();
}

class _AccountDetailPageState extends State<AccountDetailPage>
    with ActivityDataObserver<AccountDetailPage> {
  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  late final PageController _pages;
  final _activityKey = GlobalKey<ActivityFeedState>();
  var _cashKey = GlobalKey<CashPageState>();

  late Future<_OverviewRead> _account;
  Future<_BalanceRead>? _balances;

  int _section = 0;
  bool _writeReady = false, _writeBusy = false;
  GhostfolioProfile? _financialProfile;
  GhostfolioProfile? get _currentProfile => _financialProfile ?? widget.profile;
  Object? _writeError;
  int _contextRevision = 0;
  PortfolioAccount? _balanceAccount;
  bool _balanceManaged = false;
  Future<_OverviewRead>? _pendingOverview;
  Future<_OverviewRead>? _gestureOverview;
  Future<_BalanceRead>? _pendingBalances;
  Future<_BalanceRead>? _gestureBalances;

  PortfolioClient get _api => widget.client ?? PortfolioClient();

  @override
  void initState() {
    super.initState();
    _pages = PageController();
    _balanceAccount = widget.account;
    _balanceManaged = widget.account.cashManagement != null;
    widget.sessionLease?.addListener(_sessionChanged);
    _loadAccount();
  }

  @override
  void didUpdateWidget(covariant AccountDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.sessionLease, widget.sessionLease)) {
      oldWidget.sessionLease?.removeListener(_sessionChanged);
      widget.sessionLease?.addListener(_sessionChanged);
    }

    if (oldWidget.account.id != widget.account.id ||
        oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        !identical(oldWidget.sessionLease, widget.sessionLease) ||
        oldWidget.profile?.id != widget.profile?.id) {
      _contextRevision++;
      _financialProfile = null;
      _cashKey = GlobalKey<CashPageState>();
      _writeBusy = false;
      _writeError = null;
      _balanceAccount = widget.account;
      _balanceManaged = widget.account.cashManagement != null;
      _pendingOverview = null;
      _gestureOverview = null;
      _pendingBalances = null;
      _gestureBalances = null;
      _loadAccount();
      _balances = null;
      _section = 0;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients) {
          _pages.jumpToPage(0);
        }
      });
    }
  }

  @override
  void dispose() {
    widget.sessionLease?.removeListener(_sessionChanged);
    _pages.dispose();
    super.dispose();
  }

  @override
  void activityDataInvalidated() {
    if (widget.sessionLease?.isValid != true) return;
    final hadBalances = _balances != null;
    _contextRevision++;
    _pendingOverview = null;
    _gestureOverview = null;
    _pendingBalances = null;
    _gestureBalances = null;
    _balances = null;
    // Existing overview reader also enriches allocation from the catalog.
    _refreshOverview();
    if (hadBalances) _loadBalances();
  }

  void _sessionChanged() {
    if (mounted) setState(() {});
  }

  bool _can(String operation) =>
      _writeReady &&
      widget.sessionLease?.isValid == true &&
      widget.profile?.canWriteAccount(operation) == true &&
      (widget.isContextValid?.call() ?? true);

  void _watchAccount(Future<_OverviewRead> request) {
    final revision = _contextRevision;
    request.then<void>((value) {
      if (mounted &&
          revision == _contextRevision &&
          identical(_account, request) &&
          value.data.account.id == widget.account.id) {
        setState(() {
          _financialProfile = value.profile;
          _writeReady = true;
        });
      }
    }, onError: (Object error, StackTrace stack) {});
  }

  Future<void> _openWrite({required bool delete}) async {
    final operation = delete ? 'delete' : 'update';
    if (!_can(operation) || _writeBusy) return;
    final lease = widget.sessionLease!;
    final revision = _contextRevision;
    final server = widget.serverUrl, jwt = widget.jwt, id = widget.account.id;
    bool current() =>
        mounted &&
        revision == _contextRevision &&
        lease.isValid &&
        identical(lease, widget.sessionLease) &&
        server == widget.serverUrl &&
        jwt == widget.jwt &&
        id == widget.account.id &&
        (widget.isContextValid?.call() ?? true);
    final service =
        widget.accountService ??
        AccountManagementService(reader: widget.client);
    setState(() {
      _writeBusy = true;
      _writeError = null;
    });
    try {
      final profile = await _api.getProfile(serverUrl: server, jwt: jwt);
      if (!current() || !profile.canWriteAccount(operation)) return;
      final original = await service.load(
        serverUrl: server,
        jwt: jwt,
        accountId: id,
      );
      if (!mounted || !current() || !_can(operation)) return;
      final reviewKey = GlobalKey<AccountReviewPageState>();
      final result = await Navigator.of(context).push<AccountMutationResult>(
        AccountReviewRoute(
          result: () => reviewKey.currentState?.navigationResult,
          builder: (_) => delete
              ? AccountReviewPage(
                  key: reviewKey,
                  operation: 'delete',
                  serverUrl: server,
                  jwt: jwt,
                  sessionLease: lease,
                  service: service,
                  original: original,
                  isContextValid: current,
                  platformName: original.platformName,
                )
              : AccountEditorPage(
                  serverUrl: server,
                  jwt: jwt,
                  sessionLease: lease,
                  service: service,
                  client: widget.client,
                  original: original,
                  baseCurrency: profile.baseCurrency,
                  isGhostfolioNg: widget.isGhostfolioNg,
                  canConfigureCash:
                      profile.canWriteAccount('update') &&
                      profile.scopes.contains('portfolio:read:values'),
                  cashService: widget.cashService,
                  isContextValid: current,
                ),
        ),
      );
      if (mounted && current() && result != null) {
        Navigator.of(context).pop(result);
      }
    } catch (_) {
      if (current()) {
        setState(
          () => _writeError = AccountBalanceIssue.accountCurrentLoadFailed,
        );
      }
    } finally {
      if (mounted && revision == _contextRevision) {
        setState(() => _writeBusy = false);
      }
    }
  }

  Future<_OverviewRead> _readOverview({required bool refreshCatalog}) {
    final api = _api;
    final server = widget.serverUrl;
    final jwt = widget.jwt;
    final id = widget.account.id;
    final initialCatalog = widget.account;

    Future<PortfolioHistory?> performance() async {
      try {
        return await api.getAccountOverviewPerformance(
          serverUrl: server,
          jwt: jwt,
          accountId: id,
        );
      } catch (_) {
        return null;
      }
    }

    Future<AccountFinancialSummary?> summary() async {
      try {
        return await loadAccountFinancialSummary(
          client: api,
          serverUrl: server,
          jwt: jwt,
          accountId: id,
        );
      } catch (_) {
        if (refreshCatalog) rethrow;
        return null;
      }
    }

    return readFinancialContext(
      readProfile: () => api.getProfile(serverUrl: server, jwt: jwt),
      readData: (_) async {
        final values = await Future.wait<Object?>([
          api.getAccountById(serverUrl: server, jwt: jwt, accountId: id),
          if (refreshCatalog)
            api.getAccountsCatalog(serverUrl: server, jwt: jwt)
          else
            Future.value(null),
          performance(),
          summary(),
        ]);

        final account = values[0] as PortfolioAccount;
        if (account.id != id) {
          throw const FormatException('Account identity mismatch');
        }

        var catalogAccount = initialCatalog;
        final catalog = values[1] as PortfolioAccountsCatalog?;
        if (catalog != null) {
          final matches = catalog.accounts.where((account) => account.id == id);
          if (matches.length != 1) {
            throw const FormatException('Account missing from catalog');
          }
          catalogAccount = matches.single;
        }

        return (
          account: account,
          catalogAccount: catalogAccount,
          performance: values[2] as PortfolioHistory?,
          summary: values[3] as AccountFinancialSummary?,
        );
      },
    );
  }

  void _loadAccount() {
    _writeReady = false;
    _account = _readOverview(refreshCatalog: false);
    _watchAccount(_account);
  }

  bool get _balanceAccess =>
      _writeReady &&
      widget.sessionLease?.isValid == true &&
      widget.profile != null &&
      (widget.isContextValid?.call() ?? true);
  bool get _legacySave => _balanceAccess && balanceCanWrite(widget.profile!);
  bool get _legacyDelete =>
      _balanceAccess && balanceCanWrite(widget.profile!, delete: true);
  bool get _cashWrite =>
      _balanceAccess &&
      widget.isGhostfolioNg &&
      cashCanWriteProfile(
        widget.profile!.permissions,
        widget.profile!.scopes,
        widget.profile!.isRestrictedView,
      );
  bool get _canAddBalance => _balanceManaged ? _cashWrite : _legacySave;
  BalanceManagementService get _balanceService =>
      widget.balanceService ??
      BalanceManagementService(reader: _api, cashService: widget.cashService);

  void _loadBalances() {
    final revision = _contextRevision;
    final server = widget.serverUrl, jwt = widget.jwt, id = widget.account.id;
    final profile = widget.profile;
    final verifyMode =
        profile != null &&
        (balanceCanWrite(profile) ||
            balanceCanWrite(profile, delete: true) ||
            widget.isGhostfolioNg &&
                cashCanWriteProfile(
                  profile.permissions,
                  profile.scopes,
                  profile.isRestrictedView,
                ));
    final api = _api;
    final initialAccount = _balanceAccount ?? widget.account;
    final isNg = widget.isGhostfolioNg;
    final cashService = widget.cashService ?? _balanceService.cashService;

    late Future<_BalanceRead> request;
    request =
        readFinancialContext(
          readProfile: () => api.getProfile(serverUrl: server, jwt: jwt),
          readData: (_) async {
            var account = initialAccount;
            var managed = account.cashManagement != null;
            if (verifyMode) {
              account = await api.getAccountById(
                serverUrl: server,
                jwt: jwt,
                accountId: id,
              );
              if (account.id != id) {
                throw const FormatException(
                  'Balance account identity mismatch',
                );
              }
              managed = account.cashManagement != null;
              if (isNg) {
                try {
                  final cash = await cashService.load(server, jwt, id);
                  if (cash.currency != account.currency ||
                      managed && cash.revision == 0) {
                    throw const FormatException(
                      'Cash state could not be verified',
                    );
                  }
                  managed = managed || cash.revision > 0;
                } on CashUnsupported {
                  if (managed) rethrow;
                }
              }
            }
            final result = await api.getAccountBalances(
              serverUrl: server,
              jwt: jwt,
              accountId: id,
            );
            return (balances: result, account: account, managed: managed);
          },
        ).then((result) {
          if (mounted &&
              revision == _contextRevision &&
              identical(_balances, request)) {
            _financialProfile = result.profile;
            _balanceAccount = result.data.account;
            _balanceManaged = result.data.managed;
          }
          return result;
        });
    _balances = request;
    request.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
  }

  Future<void> _financialChanged({bool reloadCash = true}) async {
    if (!mounted) return;
    setState(() {
      _contextRevision++;
      _pendingOverview = null;
      _gestureOverview = null;
      _pendingBalances = null;
      _gestureBalances = null;
      _balances = null;
    });
    final revision = _contextRevision;
    await Future.wait<void>([
      _refreshOverview(),
      _refreshBalances(),
      if (reloadCash && widget.isGhostfolioNg && _cashKey.currentState != null)
        _cashKey.currentState!.refresh(),
    ]);
    if (mounted &&
        revision == _contextRevision &&
        widget.sessionLease?.isValid == true &&
        (widget.isContextValid?.call() ?? true)) {
      widget.onCashChanged?.call();
    }
  }

  Future<void> _openBalance({
    PortfolioAccountBalance? original,
    bool delete = false,
  }) async {
    if (_writeBusy || !_balanceAccess) return;
    if (original == null
        ? !_canAddBalance
        : _balanceManaged ||
              original.value == null ||
              !(delete ? _legacyDelete : _legacySave)) {
      return;
    }
    final lease = widget.sessionLease!;
    final revision = _contextRevision;
    final server = widget.serverUrl, jwt = widget.jwt, id = widget.account.id;
    bool current() =>
        mounted &&
        revision == _contextRevision &&
        lease.isValid &&
        identical(lease, widget.sessionLease) &&
        server == widget.serverUrl &&
        jwt == widget.jwt &&
        id == widget.account.id &&
        (widget.isContextValid?.call() ?? true);
    setState(() {
      _writeBusy = true;
      _writeError = null;
    });
    try {
      final service = _balanceService;
      final fresh = await service.load(
        server: server,
        jwt: jwt,
        accountId: id,
        isGhostfolioNg: widget.isGhostfolioNg,
        isCurrent: current,
      );
      if (!mounted || !current()) return;
      if (fresh.account.currency !=
          (_balanceAccount ?? widget.account).currency) {
        throw const BalanceFailure(
          'Account currency changed. Refresh Daily Balances before continuing.',
          issue: AccountBalanceIssue.balanceAccountCurrencyChanged,
        );
      }
      bool? result;
      if (fresh.managedCash) {
        if (original != null || delete) {
          throw const BalanceFailure(
            'Use Cash reconciliation for managed daily balances.',
            issue: AccountBalanceIssue.balanceUseManagedReconciliation,
          );
        }
        if (!widget.isGhostfolioNg ||
            fresh.cash == null ||
            !cashCanWriteProfile(
              fresh.profile.permissions,
              fresh.profile.scopes,
              fresh.profile.isRestrictedView,
            )) {
          throw const BalanceFailure(
            'Cash reconciliation access denied.',
            issue: AccountBalanceIssue.balanceCashAccessDenied,
          );
        }
        result = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => CashEditorPage(
              snapshot: fresh.cash!,
              account: fresh.account,
              serverUrl: server,
              jwt: jwt,
              baseCurrency: fresh.profile.baseCurrency!,
              lease: lease,
              service: widget.cashService ?? service.cashService,
              isContextValid: current,
              mode: 'CHECKPOINT',
            ),
          ),
        );
      } else {
        if (!balanceCanWrite(fresh.profile, delete: delete)) {
          throw const BalanceFailure(
            'Balance write access denied.',
            status: 403,
          );
        }
        if (original != null &&
            !sameBalance(fresh.onDate(balanceDay(original.date)), original)) {
          throw const BalanceFailure(
            'This balance changed. Refresh and review again.',
            issue: AccountBalanceIssue.balanceChangedRefresh,
          );
        }
        result = await Navigator.of(context).push<bool>(
          delete
              ? BalanceReviewRoute(
                  builder: (key) => BalanceReviewPage(
                    key: key,
                    server: server,
                    jwt: jwt,
                    lease: lease,
                    service: service,
                    reviewed: fresh,
                    date: balanceDay(original!.date),
                    original: original,
                    isCurrent: current,
                    isGhostfolioNg: widget.isGhostfolioNg,
                    delete: true,
                  ),
                )
              : MaterialPageRoute(
                  builder: (_) => BalanceEditorPage(
                    server: server,
                    jwt: jwt,
                    lease: lease,
                    service: service,
                    contextData: fresh,
                    original: original,
                    isCurrent: current,
                    isGhostfolioNg: widget.isGhostfolioNg,
                  ),
                ),
        );
      }
      if (current() && result == true) {
        setState(() => _writeBusy = false);
        await _financialChanged();
      }
    } catch (e) {
      if (current()) {
        setState(
          () => _writeError = e is BalanceFailure
              ? e
              : AccountBalanceIssue.balanceVerifyFailed,
        );
      }
    } finally {
      if (mounted && identical(lease, widget.sessionLease)) {
        setState(() => _writeBusy = false);
      }
    }
  }

  String _balanceMoney(BuildContext context, double? value, String currency) =>
      DisplayFormat.of(context).money(value, currency, detailed: true);

  Future<void> _refreshOverview({bool gesture = false}) async {
    if (!mounted) return;
    var request = _pendingOverview;
    if (request == null) {
      final next = _readOverview(refreshCatalog: true);
      request = next;
      setState(() {
        _account = next;
        _writeReady = false;
        _watchAccount(next);
        _pendingOverview = next;
        _gestureOverview = gesture ? next : null;
      });
    }
    try {
      await request;
    } catch (_) {
      // The FutureBuilder displays errors.
    } finally {
      if (mounted && identical(_pendingOverview, request)) {
        setState(() {
          _pendingOverview = null;
          _gestureOverview = null;
        });
      }
    }
  }

  Future<void> _refreshBalances({bool gesture = false}) async {
    if (!mounted) return;
    var request = _pendingBalances;
    if (request == null) {
      setState(() {
        _loadBalances();
        request = _balances!;
        _pendingBalances = request;
        _gestureBalances = gesture ? request : null;
      });
    }
    try {
      await request;
    } catch (_) {
      // The FutureBuilder displays the request error.
    } finally {
      if (mounted && identical(_pendingBalances, request)) {
        setState(() {
          _pendingBalances = null;
          _gestureBalances = null;
        });
      }
    }
  }

  void _selectSection(int index) {
    if (!_pages.hasClients) return;
    _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
    );
  }

  void _onPageChanged(int index) {
    if (index == 1 && _balances == null) {
      _loadBalances();
    }
    setState(() => _section = index);
  }

  String _money(BuildContext context, double? value, String currency) =>
      DisplayFormat.of(context).money(value, currency);

  String _percent(BuildContext context, double? value) =>
      DisplayFormat.of(context).percent(value);

  String _date(BuildContext context, DateTime date) =>
      DisplayFormat.of(context).date(date);

  Widget _metric(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(fontWeight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _overview() {
    return FutureBuilder<_OverviewRead>(
      future: _account,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done &&
            !(identical(_gestureOverview, _account) && snapshot.hasData)) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return _errorPage(
            _l10n.accountDetailsFailed,
            () => _refreshOverview(),
          );
        }

        final read = snapshot.requireData;
        final account = read.data.account;
        final baseCurrency = read.baseCurrency!;
        final performance = snapshot.connectionState == ConnectionState.done
            ? read.data.performance
            : null;
        final summary = read.data.summary;
        final change = performance?.changeWithCurrencyEffect;
        final percent = performance?.returnPercentageWithCurrencyEffect;
        final taxesReconciled =
            account.dividends != null &&
            summary?.dividendTaxes != null &&
            summary?.dividendGross != null &&
            dividendsReconcile(account.dividends!, summary!.dividendGross!);

        if (account.id != widget.account.id) {
          return _errorPage(
            _l10n.accountDetailsMismatch,
            () => _refreshOverview(),
          );
        }

        return RefreshIndicator(
          key: const ValueKey('account-overview-pull-refresh'),
          onRefresh: () => _refreshOverview(gesture: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            key: const ValueKey('account-detail-overview'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text(
                account.name,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (account.platformName != null) Text(account.platformName!),
              const SizedBox(height: 16),
              Text(
                _l10n.accountDetails,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              _metric(_l10n.commonCurrency, account.currency),
              if (account.balance != null)
                _metric(
                  _l10n.accountCashBalance,
                  _money(context, account.balance, account.currency),
                  color: accountBalanceColor(context, account.balance),
                ),
              if (account.value != null)
                _metric(
                  _l10n.accountHoldingsValue,
                  _money(context, account.value, baseCurrency),
                ),
              _metric(
                _l10n.portfolioChangeFx,
                _money(context, change, baseCurrency),
                color: holdingReturnColor(
                  Theme.of(context).colorScheme,
                  change,
                ),
              ),
              _metric(
                _l10n.portfolioReturnFx,
                _percent(context, percent),
                color: holdingReturnColor(
                  Theme.of(context).colorScheme,
                  percent,
                ),
              ),
              if ((read.data.catalogAccount.allocation ?? account.allocation) !=
                  null)
                _metric(
                  _l10n.accountPortfolioAllocation,
                  _percent(
                    context,
                    read.data.catalogAccount.allocation ?? account.allocation,
                  ),
                ),
              if (account.activitiesCount != null)
                _metric(
                  _l10n.financialTransactions,
                  account.activitiesCount.toString(),
                ),

              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (summary?.tradingFees != null) ...[
                    const Divider(height: 24),
                    Text(
                      _l10n.accountFeesPaid,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    _metric(
                      _l10n.accountTradingFees,
                      _money(context, summary!.tradingFees, baseCurrency),
                    ),
                  ],
                  if (account.interest != null) ...[
                    const Divider(height: 24),
                    Text(
                      _l10n.financialInterest,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    _metric(
                      _l10n.accountInterestReceived,
                      _money(context, account.interest, baseCurrency),
                    ),
                  ],
                  if (account.dividends != null) ...[
                    const Divider(height: 24),
                    Text(
                      _l10n.financialDividends,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    _metric(
                      _l10n.accountGrossDividends,
                      _money(context, account.dividends, baseCurrency),
                    ),
                    if (taxesReconciled) ...[
                      _metric(
                        _l10n.accountDividendTaxes,
                        _money(context, summary.dividendTaxes, baseCurrency),
                      ),
                      _metric(
                        _l10n.accountNetDividends,
                        _money(
                          context,
                          account.dividends! - summary.dividendTaxes!,
                          baseCurrency,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
              const SizedBox(height: 16),
              Text(_l10n.accountDetailsCurrencyNotice),
            ],
          ),
        );
      },
    );
  }

  Widget _balancesPage() {
    final future = _balances;

    if (future == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return FutureBuilder<_BalanceRead>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done &&
            !(identical(_gestureBalances, _balances) && snapshot.hasData)) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return _errorPage(
            _l10n.balanceHistoryFailed,
            () => _refreshBalances(),
          );
        }

        final read = snapshot.requireData;
        final baseCurrency = read.baseCurrency!;
        final balanceAccount = read.data.account;
        final balanceManaged = read.data.managed;
        final ready = snapshot.connectionState == ConnectionState.done;
        final balances = [...read.data.balances.balances]
          ..sort((a, b) => b.date.compareTo(a.date));

        return RefreshIndicator(
          key: const ValueKey('account-balances-pull-refresh'),
          onRefresh: () => _refreshBalances(gesture: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            key: const ValueKey('account-detail-balances'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _l10n.balanceCount(balances.length),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (ready && _canAddBalance)
                    IconButton(
                      key: const ValueKey('balance-create'),
                      tooltip: balanceManaged
                          ? _l10n.balanceReconcile
                          : _l10n.balanceAdd,
                      onPressed: _writeBusy ? null : () => _openBalance(),
                      icon: const Icon(Icons.add),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                balanceManaged
                    ? _l10n.balanceProjectedNotice
                    : _l10n.balanceRecordedNotice,
              ),
              const SizedBox(height: 12),
              if (balances.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_l10n.balanceEmpty),
                ),
              for (final balance in balances)
                Card(
                  key: ValueKey('balance-${balance.id}'),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _date(context, balance.date),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        _metric(
                          _l10n.balanceLabel,
                          _balanceMoney(
                            context,
                            balance.value,
                            balanceAccount.currency,
                          ),
                          color: accountBalanceColor(context, balance.value),
                        ),
                        if (baseCurrency.isNotEmpty)
                          _metric(
                            _l10n.balanceBaseValue,
                            _balanceMoney(
                              context,
                              balance.valueInBaseCurrency,
                              baseCurrency,
                            ),
                            color: accountBalanceColor(
                              context,
                              balance.valueInBaseCurrency,
                            ),
                          ),
                        if (ready &&
                            !balanceManaged &&
                            balance.value != null &&
                            (_legacySave || _legacyDelete))
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (_legacySave)
                                IconButton(
                                  key: ValueKey('balance-edit-${balance.id}'),
                                  tooltip: _l10n.balanceEdit,
                                  onPressed: _writeBusy
                                      ? null
                                      : () => _openBalance(original: balance),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                              if (_legacyDelete)
                                IconButton(
                                  key: ValueKey('balance-delete-${balance.id}'),
                                  tooltip: _l10n.balanceDelete,
                                  onPressed: _writeBusy
                                      ? null
                                      : () => _openBalance(
                                          original: balance,
                                          delete: true,
                                        ),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                            ],
                          ),
                        if (balance.comment != null &&
                            balance.comment!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(balance.comment!),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _errorPage(String message, VoidCallback retry) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 40),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: retry, child: Text(_l10n.commonRetry)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.account.name),
        actions: [
          if (_section == 0 && _can('update'))
            IconButton(
              key: const ValueKey('account-detail-edit'),
              tooltip: _l10n.accountEdit,
              icon: const Icon(Icons.edit_outlined),
              onPressed: _writeBusy ? null : () => _openWrite(delete: false),
            ),
          if (_section == 0 && _can('delete'))
            IconButton(
              key: const ValueKey('account-detail-delete'),
              tooltip: _l10n.accountDelete,
              icon: const Icon(Icons.delete_outline),
              onPressed: _writeBusy ? null : () => _openWrite(delete: true),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_writeBusy) const LinearProgressIndicator(),
            if (_writeError != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  localizedAccountBalanceFailure(
                    _l10n,
                    _writeError,
                    balance: true,
                  ),
                ),
              ),
            Expanded(
              child: PageView(
                key: const ValueKey('account-detail-pages'),
                controller: _pages,
                onPageChanged: _onPageChanged,
                children: [
                  _overview(),
                  _balancesPage(),
                  _AccountActivityKeepAlive(
                    child: ActivityFeed(
                      key: _activityKey,
                      baseCurrency:
                          _currentProfile?.baseCurrency ?? widget.baseCurrency,
                      serverUrl: widget.serverUrl,
                      jwt: widget.jwt,
                      accountId: widget.account.id,
                      active: _section == 2,
                      client: widget.client,
                    ),
                  ),
                  if (widget.isGhostfolioNg &&
                      widget.sessionLease != null &&
                      widget.profile != null)
                    CashPage(
                      key: _cashKey,
                      serverUrl: widget.serverUrl,
                      jwt: widget.jwt,
                      accountId: widget.account.id,
                      baseCurrency:
                          _currentProfile?.baseCurrency ?? widget.baseCurrency,
                      lease: widget.sessionLease!,
                      profile: _currentProfile!,
                      service:
                          widget.cashService ??
                          CashService(reader: widget.client),
                      isContextValid: () =>
                          mounted && (widget.isContextValid?.call() ?? true),
                      onChanged: () => _financialChanged(reloadCash: false),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section,
        onDestinationSelected: _selectSection,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: _l10n.navigationOverview,
          ),
          NavigationDestination(
            icon: const Icon(Icons.history),
            label: _l10n.balanceNavigation,
          ),
          NavigationDestination(
            icon: const Icon(Icons.swap_horiz),
            label: _l10n.navigationActivity,
          ),
          if (widget.isGhostfolioNg &&
              widget.sessionLease != null &&
              widget.profile != null)
            NavigationDestination(
              icon: const Icon(Icons.account_balance_outlined),
              label: _l10n.portfolioCash,
            ),
        ],
      ),
    );
  }
}

class _AccountActivityKeepAlive extends StatefulWidget {
  const _AccountActivityKeepAlive({required this.child});

  final Widget child;

  @override
  State<_AccountActivityKeepAlive> createState() =>
      _AccountActivityKeepAliveState();
}

class _AccountActivityKeepAliveState extends State<_AccountActivityKeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
