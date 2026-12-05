import 'activity_data_changes.dart';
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
  late final PageController _pages;
  final _activityKey = GlobalKey<ActivityFeedState>();
  var _cashKey = GlobalKey<CashPageState>();

  late Future<PortfolioAccount> _account;
  Future<PortfolioAccountBalances>? _balances;
  Future<AccountFinancialSummary>? _financialSummary;
  Future<PortfolioHistory?>? _performance;

  int _section = 0;
  bool _writeReady = false, _writeBusy = false;
  String? _writeError;
  int _contextRevision = 0;
  PortfolioAccount? _catalogAccount;
  PortfolioAccount? _balanceAccount;
  bool _balanceManaged = false;
  Future<PortfolioAccount>? _pendingOverview;
  Future<PortfolioAccount>? _gestureOverview;
  Future<PortfolioAccountBalances>? _pendingBalances;
  Future<PortfolioAccountBalances>? _gestureBalances;

  PortfolioClient get _api => widget.client ?? PortfolioClient();

  @override
  void initState() {
    super.initState();
    _pages = PageController();
    _catalogAccount = widget.account;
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
      _cashKey = GlobalKey<CashPageState>();
      _writeBusy = false;
      _writeError = null;
      _catalogAccount = widget.account;
      _balanceAccount = widget.account;
      _balanceManaged = widget.account.cashManagement != null;
      _pendingOverview = null;
      _gestureOverview = null;
      _pendingBalances = null;
      _gestureBalances = null;
      _loadAccount();
      _balances = null;
      _financialSummary = null;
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

  void _watchAccount(Future<PortfolioAccount> request) {
    final revision = _contextRevision;
    request.then<void>((value) {
      if (mounted &&
          revision == _contextRevision &&
          identical(_account, request) &&
          value.id == widget.account.id) {
        setState(() => _writeReady = true);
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
                  platformName:
                      original.platformName ??
                      (original.platformId == null
                          ? 'None'
                          : 'Existing platform'),
                )
              : AccountEditorPage(
                  serverUrl: server,
                  jwt: jwt,
                  sessionLease: lease,
                  service: service,
                  client: widget.client,
                  original: original,
                  baseCurrency: widget.baseCurrency,
                  isGhostfolioNg: widget.isGhostfolioNg,
                  canConfigureCash:
                      widget.profile?.canWriteAccount('update') == true &&
                      widget.profile!.scopes.contains('portfolio:read:values'),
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
          () => _writeError =
              'Could not load the current account. Refresh and try again.',
        );
      }
    } finally {
      if (mounted && revision == _contextRevision) {
        setState(() => _writeBusy = false);
      }
    }
  }

  Future<PortfolioHistory?> _readPerformance() async {
    try {
      return await _api.getAccountOverviewPerformance(
        serverUrl: widget.serverUrl,
        jwt: widget.jwt,
        accountId: widget.account.id,
      );
    } catch (_) {
      // Optional indicators must remain unavailable, never inferred as zero.
      return null;
    }
  }

  void _loadAccount() {
    _performance = _readPerformance();
    _writeReady = false;
    _financialSummary = null;
    _account = _api.getAccountById(
      serverUrl: widget.serverUrl,
      jwt: widget.jwt,
      accountId: widget.account.id,
    );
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
    late Future<PortfolioAccountBalances> request;
    request = () async {
      var account = _balanceAccount ?? widget.account;
      var managed = account.cashManagement != null;
      if (verifyMode) {
        account = await _api.getAccountById(
          serverUrl: server,
          jwt: jwt,
          accountId: id,
        );
        if (account.id != id) {
          throw const FormatException('Balance account identity mismatch');
        }
        managed = account.cashManagement != null;
        if (widget.isGhostfolioNg) {
          try {
            final cash =
                await (widget.cashService ?? _balanceService.cashService).load(
                  server,
                  jwt,
                  id,
                );
            if (cash.currency != account.currency ||
                managed && cash.revision == 0) {
              throw const FormatException('Cash state could not be verified');
            }
            managed = managed || cash.revision > 0;
          } on CashUnsupported {
            if (managed) rethrow;
          }
        }
      }
      final result = await _api.getAccountBalances(
        serverUrl: server,
        jwt: jwt,
        accountId: id,
      );
      if (mounted &&
          revision == _contextRevision &&
          identical(_balances, request)) {
        _balanceAccount = account;
        _balanceManaged = managed;
      }
      return result;
    }();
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
      _financialSummary = null;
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
        );
      }
      bool? result;
      if (fresh.managedCash) {
        if (original != null || delete) {
          throw const BalanceFailure(
            'Use Cash reconciliation for managed daily balances.',
          );
        }
        if (!widget.isGhostfolioNg ||
            fresh.cash == null ||
            !cashCanWriteProfile(
              fresh.profile.permissions,
              fresh.profile.scopes,
              fresh.profile.isRestrictedView,
            )) {
          throw const BalanceFailure('Cash reconciliation access denied.');
        }
        result = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => CashEditorPage(
              snapshot: fresh.cash!,
              account: fresh.account,
              serverUrl: server,
              jwt: jwt,
              baseCurrency: widget.baseCurrency,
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
          () => _writeError = e is BalanceFailure ? e.message : 'Could not verify the account and its balance history. Refresh and try again.',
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
      final revision = _contextRevision;
      final api = _api;
      final server = widget.serverUrl;
      final jwt = widget.jwt;
      final id = widget.account.id;
      late Future<PortfolioAccount> next;
      next = () async {
        final values = await Future.wait<Object>([
          api.getAccountById(serverUrl: server, jwt: jwt, accountId: id),
          api.getAccountsCatalog(serverUrl: server, jwt: jwt),
          loadAccountFinancialSummary(
            client: api,
            serverUrl: server,
            jwt: jwt,
            accountId: id,
          ),
        ]);
        final account = values[0] as PortfolioAccount;
        if (account.id != id) {
          throw const FormatException('Account identity mismatch');
        }
        final catalog = values[1] as PortfolioAccountsCatalog;
        final matches = catalog.accounts.where((account) => account.id == id);
        if (matches.length != 1) {
          throw const FormatException('Account missing from catalog');
        }
        if (mounted &&
            revision == _contextRevision &&
            identical(_account, next)) {
          _catalogAccount = matches.single;
          _financialSummary = Future.value(
            values[2] as AccountFinancialSummary,
          );
        }
        return account;
      }();
      request = next;
      setState(() {
        _account = next;
        _performance = _readPerformance();
        _writeReady = false;
        _watchAccount(next);
        _pendingOverview = next;
        _gestureOverview = gesture ? next : null;
      });
    }
    final performance = _performance;
    try {
      await Future.wait<Object?>([request, ?performance]);
    } catch (_) {
      // The FutureBuilder displays errors; never publish partial enrichment.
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
    return FutureBuilder<PortfolioAccount>(
      future: _account,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done &&
            !(identical(_gestureOverview, _account) && snapshot.hasData)) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return _errorPage(
            'Could not load account details.',
            () => _refreshOverview(),
          );
        }

        final account = snapshot.requireData;

        if (account.id != widget.account.id) {
          return _errorPage(
            'Account details do not match the selected account.',
            () => _refreshOverview(),
          );
        }

        _financialSummary ??= loadAccountFinancialSummary(
          client: _api,
          serverUrl: widget.serverUrl,
          jwt: widget.jwt,
          accountId: account.id,
        );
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
                'Account details',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              _metric('Currency', account.currency),
              if (account.balance != null)
                _metric(
                  'Cash balance',
                  _money(context, account.balance, account.currency),
                  color: accountBalanceColor(context, account.balance),
                ),
              if (account.value != null)
                _metric(
                  'Holdings value',
                  _money(context, account.value, widget.baseCurrency),
                ),
              FutureBuilder<PortfolioHistory?>(
                future: _performance,
                builder: (context, performanceSnapshot) {
                  // FutureBuilder retains old data when its future changes.
                  // A new account/session/refresh must never show that old return.
                  final performance =
                      snapshot.connectionState == ConnectionState.done &&
                          performanceSnapshot.connectionState ==
                              ConnectionState.done
                      ? performanceSnapshot.data
                      : null;
                  final change = widget.baseCurrency.trim().isEmpty
                      ? null
                      : performance?.changeWithCurrencyEffect;
                  final percent =
                      performance?.returnPercentageWithCurrencyEffect;
                  return Column(
                    children: [
                      _metric(
                        'Change incl. FX',
                        _money(context, change, widget.baseCurrency),
                        color: holdingReturnColor(
                          Theme.of(context).colorScheme,
                          change,
                        ),
                      ),
                      _metric(
                        'Return incl. FX',
                        _percent(context, percent),
                        color: holdingReturnColor(
                          Theme.of(context).colorScheme,
                          percent,
                        ),
                      ),
                    ],
                  );
                },
              ),
              if ((_catalogAccount?.allocation ?? account.allocation) != null)
                _metric(
                  'Portfolio allocation',
                  _percent(
                    context,
                    _catalogAccount?.allocation ?? account.allocation,
                  ),
                ),
              if (account.activitiesCount != null)
                _metric('Transactions', account.activitiesCount.toString()),
              FutureBuilder<AccountFinancialSummary>(
                future: _financialSummary,
                builder: (context, summarySnapshot) {
                  final summary = summarySnapshot.data;
                  final taxesReconciled =
                      account.dividends != null &&
                      summary?.dividendTaxes != null &&
                      summary?.dividendGross != null &&
                      dividendsReconcile(
                        account.dividends!,
                        summary!.dividendGross!,
                      );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (summary?.tradingFees != null) ...[
                        const Divider(height: 24),
                        Text(
                          'Fees paid',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        _metric(
                          'Trading fees',
                          _money(
                            context,
                            summary!.tradingFees,
                            widget.baseCurrency,
                          ),
                        ),
                      ],
                      if (account.interest != null) ...[
                        const Divider(height: 24),
                        Text(
                          'Interest',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        _metric(
                          'Interest received',
                          _money(
                            context,
                            account.interest,
                            widget.baseCurrency,
                          ),
                        ),
                      ],
                      if (account.dividends != null) ...[
                        const Divider(height: 24),
                        Text(
                          'Dividends',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        _metric(
                          'Gross dividends',
                          _money(
                            context,
                            account.dividends,
                            widget.baseCurrency,
                          ),
                        ),
                        if (taxesReconciled) ...[
                          _metric(
                            'Of which taxes',
                            _money(
                              context,
                              summary.dividendTaxes,
                              widget.baseCurrency,
                            ),
                          ),
                          _metric(
                            'Net dividends',
                            _money(
                              context,
                              account.dividends! - summary.dividendTaxes!,
                              widget.baseCurrency,
                            ),
                          ),
                        ],
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'Cash balance is shown in the account currency. '
                'Holdings value and dividends are shown in the '
                'portfolio base currency.',
              ),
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

    return FutureBuilder<PortfolioAccountBalances>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done &&
            !(identical(_gestureBalances, _balances) && snapshot.hasData)) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return _errorPage(
            'Could not load account balance history.',
            () => _refreshBalances(),
          );
        }

        final balances = [...snapshot.requireData.balances]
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
                      'Daily Balances (${balances.length})',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (_canAddBalance)
                    IconButton(
                      key: const ValueKey('balance-create'),
                      tooltip: _balanceManaged
                          ? 'Reconcile balance'
                          : 'Add balance',
                      onPressed: _writeBusy ? null : () => _openBalance(),
                      icon: const Icon(Icons.add),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _balanceManaged
                    ? 'Daily projections generated by Cash Movements. Change a balance through a reviewed reconciliation.'
                    : 'Recorded daily account balances, not individual cash movements. Missing dates are not filled in by the client.',
              ),
              const SizedBox(height: 12),
              if (balances.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No recorded balances.'),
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
                          'Balance',
                          _balanceMoney(
                            context,
                            balance.value,
                            (_balanceAccount ?? widget.account).currency,
                          ),
                          color: accountBalanceColor(context, balance.value),
                        ),
                        if (widget.baseCurrency.isNotEmpty)
                          _metric(
                            'Base currency value',
                            _balanceMoney(
                              context,
                              balance.valueInBaseCurrency,
                              widget.baseCurrency,
                            ),
                            color: accountBalanceColor(
                              context,
                              balance.valueInBaseCurrency,
                            ),
                          ),
                        if (!_balanceManaged &&
                            balance.value != null &&
                            (_legacySave || _legacyDelete))
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (_legacySave)
                                IconButton(
                                  key: ValueKey('balance-edit-${balance.id}'),
                                  tooltip: 'Edit balance',
                                  onPressed: _writeBusy
                                      ? null
                                      : () => _openBalance(original: balance),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                              if (_legacyDelete)
                                IconButton(
                                  key: ValueKey('balance-delete-${balance.id}'),
                                  tooltip: 'Delete balance',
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
            FilledButton(onPressed: retry, child: const Text('Retry')),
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
              tooltip: 'Edit account',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _writeBusy ? null : () => _openWrite(delete: false),
            ),
          if (_section == 0 && _can('delete'))
            IconButton(
              key: const ValueKey('account-detail-delete'),
              tooltip: 'Delete account',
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
                child: Text(_writeError!),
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
                      baseCurrency: widget.baseCurrency,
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
                      baseCurrency: widget.baseCurrency,
                      lease: widget.sessionLease!,
                      profile: widget.profile!,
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
          const NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            label: 'Overview',
          ),
          const NavigationDestination(
            icon: Icon(Icons.history),
            label: 'Balances',
          ),
          const NavigationDestination(
            icon: Icon(Icons.swap_horiz),
            label: 'Activity',
          ),
          if (widget.isGhostfolioNg &&
              widget.sessionLease != null &&
              widget.profile != null)
            const NavigationDestination(
              icon: Icon(Icons.account_balance_outlined),
              label: 'Cash',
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
